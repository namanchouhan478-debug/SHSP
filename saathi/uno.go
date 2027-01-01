package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"log"
	"strings"
	"sync"
	"time"
)

type port interface {
	io.ReadWriteCloser
	DTR(on bool) // also RTS
	Drain()
}
type unoT struct {
	sync.Mutex
	port, lcd, msg, flash string
	busy, want            bool
	p, t                  int
	l                     [2]string
	dirty, off            bool
	idle                  chan struct{}
}

var uno = &unoT{p: 900, t: 900, l: [2]string{"SAATHI", "Ready"}, msg: "Uno is not connected", idle: make(chan struct{})}

// let go of the USB port, so that the next version can use it
func (u *unoT) halt() {
	u.Lock()
	u.off = true
	u.Unlock()
	select {
	case <-u.idle:
	case <-time.After(5 * time.Second):
	}
}

type unoS struct {
	port, lcd, msg, flash string
	busy                  bool
}

func (u *unoT) status() unoS {
	u.Lock()
	defer u.Unlock()
	return unoS{u.port, u.lcd, u.msg, u.flash, u.busy || u.want}
}
func clean(s string) string {
	b := []byte{}
	for _, c := range s {
		if c >= 32 && c < 127 && len(b) < 16 {
			b = append(b, byte(c))
		}
	}
	return string(b)
}
func (u *unoT) set(p, t *float64, a, b *string) {
	u.Lock()
	defer u.Unlock()
	if p != nil {
		u.p = int(*p*10 + .5)
	}
	if t != nil {
		u.t = int(*t*10 + .5)
	}
	if a != nil {
		u.l[0] = clean(*a)
	}
	if b != nil {
		u.l[1] = clean(*b)
	}
	u.dirty = true
}
func (u *unoT) askFlash() {
	u.Lock()
	u.want = true
	u.flash = "Looking for the Uno..."
	u.Unlock()
}
func (u *unoT) say(msg string) { u.Lock(); u.msg = msg; u.Unlock() }
func (u *unoT) fl(s string)    { u.Lock(); u.flash = s; u.Unlock(); log.Println("flash:", s) }

func read(p port, d time.Duration, want int, until byte) []byte {
	var o []byte
	b := make([]byte, 64)
	for end := time.Now().Add(d); time.Now().Before(end); {
		n, e := p.Read(b)
		o = append(o, b[:n]...)
		if e != nil || (want > 0 && len(o) >= want) || (until != 0 && bytes.IndexByte(o, until) >= 0) {
			break
		}
	}
	return o
}

// ask the board who it is. Opening the port restarts an Uno, so give it time.
func hello(p port) string {
	time.Sleep(1900 * time.Millisecond)
	p.Drain()
	for i := 0; i < 3; i++ {
		if _, e := p.Write([]byte("\n?\n")); e != nil {
			return ""
		}
		s := string(read(p, 700*time.Millisecond, 0, '\n'))
		if k := strings.Index(s, "SAATHI"); k >= 0 {
			return strings.TrimSpace(s[k:])
		}
	}
	return ""
}

func (u *unoT) loop() {
	tried := map[string]time.Time{}
	for {
		u.Lock()
		w := u.want
		off := u.off
		u.Unlock()
		if off {
			close(u.idle)
			return
		}
		ports := listPorts()
		if w {
			u.doFlash(ports)
			tried = map[string]time.Time{}
			continue
		}
		if len(ports) == 0 {
			tried = map[string]time.Time{}
			u.say("Uno is not connected")
		}
		for _, n := range ports {
			if t, ok := tried[n]; ok && time.Since(t) < 60*time.Second {
				continue
			}
			tried[n] = time.Now()
			p, e := openPort(n)
			if e != nil {
				u.say(n + " does not open. Close the Arduino IDE if it is open.")
				continue
			}
			h := hello(p)
			if h == "" {
				p.Close()
				u.say(n + ": a board is there, but the Saathi code is not in it")
				continue
			}
			lcd := ""
			if k := strings.Index(h, "LCD="); k >= 0 && h[k+4:] != "0" {
				lcd = h[k+4:]
			}
			u.Lock()
			u.port, u.lcd, u.msg, u.dirty = n, lcd, "Uno is connected", true
			u.Unlock()
			log.Println("uno", n, h)
			u.talk(p)
			p.Close()
			u.Lock()
			u.port, u.lcd = "", ""
			if !u.want {
				u.msg = "The Uno cable came out"
			}
			u.Unlock()
			delete(tried, n)
		}
		time.Sleep(1500 * time.Millisecond)
	}
}

func (u *unoT) talk(p port) {
	var lp, lt = -1, -1
	var ll [2]string
	ll[0], ll[1] = "\x00", "\x00"
	last := time.Now()
	miss := 0
	for {
		u.Lock()
		if u.want || u.off {
			u.Unlock()
			return
		}
		a, b, l := u.p, u.t, u.l
		u.Unlock()
		s := ""
		if a != lp || b != lt {
			s = fmt.Sprintf("M%d,%d\n", a, b)
			lp, lt = a, b
		}
		for i := range l {
			if l[i] != ll[i] {
				s += fmt.Sprintf("L%d%s\n", i, l[i])
				ll[i] = l[i]
			}
		}
		if s != "" {
			if _, e := p.Write([]byte(s)); e != nil {
				return
			}
		}
		if time.Since(last) > 3*time.Second { // still there?
			last = time.Now()
			p.Drain()
			if _, e := p.Write([]byte("?\n")); e != nil {
				return
			}
			if !strings.Contains(string(read(p, 800*time.Millisecond, 0, '\n')), "SAATHI") {
				if miss++; miss >= 3 {
					return
				}
			} else {
				miss = 0
			}
		}
		time.Sleep(50 * time.Millisecond)
	}
}

// ---- put the program into the Uno (STK500v1, the Uno's own bootloader)
func (u *unoT) doFlash(ports []string) {
	u.Lock()
	u.want, u.busy = false, true
	u.Unlock()
	defer func() { u.Lock(); u.busy = false; u.Unlock() }()
	if len(ports) == 0 {
		u.fl("Uno not found. Plug the USB cable in again, then press the button.")
		return
	}
	var last error
	for _, n := range ports {
		u.fl(n + ": putting the code in...")
		p, e := openPort(n)
		if e != nil {
			last = errors.New(n + " does not open, close the Arduino IDE")
			continue
		}
		e = stk(p, unoBin, func(k int) { u.Lock(); u.flash = fmt.Sprintf("%s: %d%%", n, k); u.Unlock() })
		p.Close()
		if e == nil {
			u.fl("Done! The code is in the Uno (" + n + ").")
			return
		}
		last = e
		log.Println(n, e)
	}
	u.fl("Did not work: " + last.Error())
}

func stk(p port, bin []byte, pct func(int)) error {
	cmd := func(b []byte, n int, d time.Duration) ([]byte, error) {
		if _, e := p.Write(append(b, 0x20)); e != nil {
			return nil, e
		}
		r := read(p, d, n+2, 0)
		if len(r) != n+2 || r[0] != 0x14 || r[n+1] != 0x10 {
			return nil, errors.New("the Uno did not answer")
		}
		return r[1 : n+1], nil
	}
	ok := false
	for t := 0; t < 4 && !ok; t++ {
		p.DTR(false)
		time.Sleep(60 * time.Millisecond)
		p.DTR(true)
		time.Sleep(time.Duration(60+t*60) * time.Millisecond)
		for i := 0; i < 6 && !ok; i++ {
			p.Drain()
			_, e := cmd([]byte{0x30}, 0, 220*time.Millisecond)
			ok = e == nil
		}
	}
	if !ok {
		return errors.New("the Uno did not answer. Try another cable")
	}
	time.Sleep(30 * time.Millisecond)
	p.Drain()
	sig, e := cmd([]byte{0x75}, 3, time.Second)
	if e != nil {
		return e
	}
	if sig[0] != 0x1e || sig[1] != 0x95 || (sig[2] != 0x0f && sig[2] != 0x14 && sig[2] != 0x16) {
		return fmt.Errorf("ye Arduino Uno nahi lag raha (%x)", sig)
	}
	if _, e = cmd([]byte{0x50}, 0, time.Second); e != nil {
		return e
	}
	for len(bin)%128 != 0 {
		bin = append(bin, 0xff)
	}
	for pass := 0; pass < 2; pass++ {
		for a := 0; a < len(bin); a += 128 {
			w := a / 2
			if _, e = cmd([]byte{0x55, byte(w), byte(w >> 8)}, 0, time.Second); e != nil {
				return e
			}
			if pass == 0 {
				_, e = cmd(append([]byte{0x64, 0, 128, 'F'}, bin[a:a+128]...), 0, time.Second)
			} else {
				var r []byte
				r, e = cmd([]byte{0x74, 0, 128, 'F'}, 128, time.Second)
				if e == nil && !bytes.Equal(r, bin[a:a+128]) {
					e = errors.New("the code was not written correctly, press the button again")
				}
			}
			if e != nil {
				return e
			}
			pct((pass*len(bin) + a + 128) * 100 / (2 * len(bin)))
		}
	}
	cmd([]byte{0x51}, 0, time.Second)
	return nil
}
