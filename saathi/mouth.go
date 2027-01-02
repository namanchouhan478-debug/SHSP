package main

import (
	"encoding/json"
	"io"
	"log"
	"net/http"
	"os/exec"
	"path/filepath"
	"sync"
	"sync/atomic"
	"time"
)

// The better voice: a small window of Microsoft Edge only speaks (its Hindi voice "Swara"),
// while Chrome goes on seeing and hearing. Without Edge or internet Chrome's own voice speaks.

type say struct {
	Id   int64   `json:"id"`
	Text string  `json:"text,omitempty"`
	Vol  int     `json:"vol"`
	Rate float64 `json:"rate,omitempty"`
	Stop bool    `json:"stop,omitempty"`
	Quit bool    `json:"quit,omitempty"`
}
type told struct {
	id      int64
	ev, err string
}

var mouth struct {
	mu    sync.Mutex
	page  string // the window that is in use; an older one closes itself
	voice string
	seen  time.Time
	cmd   *exec.Cmd
	tried time.Time
	tries int
	next  chan struct{} // closed when another window takes over
}
var mouthWant atomic.Bool
var mouthSeq atomic.Int64
var mouthIn = make(chan say, 8)
var mouthOut = make(chan told, 32)
var mouthOne sync.Mutex

func mouthVoice() string {
	mouth.mu.Lock()
	defer mouth.mu.Unlock()
	if time.Since(mouth.seen) > 30*time.Second {
		return ""
	}
	return mouth.voice
}

func mouthKill() {
	mouth.mu.Lock()
	c := mouth.cmd
	mouth.cmd, mouth.voice, mouth.seen = nil, "", time.Time{}
	mouth.mu.Unlock()
	if c != nil {
		killTree(c)
	}
}

func mouthLoop() {
	for ; ; time.Sleep(2 * time.Second) {
		select {
		case <-quit:
			return
		default:
		}
		mouth.mu.Lock()
		alive, c, tried, n := time.Since(mouth.seen) < 30*time.Second, mouth.cmd, mouth.tried, mouth.tries
		mouth.mu.Unlock()
		if !mouthWant.Load() {
			if c != nil {
				mouthKill()
			}
			continue
		}
		wait := 45 * time.Second // try again slowly if it does not work on this computer
		if n > 4 {
			wait = 30 * time.Minute
		}
		b := edge()
		if alive || b == "" || time.Since(tried) < wait {
			continue
		}
		mouthKill()
		c = exec.Command(b, "--user-data-dir="+filepath.Join(dir, "edge"), "--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required",
			"--disable-background-timer-throttling", "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows", "--hide-crash-restore-bubble", "--disable-features=Translate,msSleepingTabs",
			"--window-size=320,200", "--window-position=-4000,-4000", "--app=http://"+addr+"/mouth.html")
		e := c.Start()
		mouth.mu.Lock()
		mouth.tried = time.Now()
		mouth.tries++
		if e == nil {
			mouth.cmd = c
		}
		mouth.mu.Unlock()
		if e != nil {
			log.Println("voice window:", e)
			continue
		}
		log.Println("voice window opened")
		go c.Wait()
		go hideMouth()
	}
}

func mouthRoutes(m *http.ServeMux) {
	// the speaking window waits here for the next sentence
	m.HandleFunc("/api/mouth", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Page, Voice, Ev, Err string
			Id                   int64
		}
		if r.Method != "POST" || json.NewDecoder(io.LimitReader(r.Body, 4096)).Decode(&q) != nil {
			http.Error(w, "bad", 400)
			return
		}
		mouth.mu.Lock()
		if q.Ev == "new" {
			mouth.page = q.Page
			if mouth.next != nil {
				close(mouth.next)
			}
			mouth.next = make(chan struct{})
		}
		mine, next := q.Page == mouth.page, mouth.next
		if mine {
			if mouth.voice == "" && q.Voice != "" {
				mouth.tries = 0
				log.Println("voice:", q.Voice)
			}
			mouth.voice, mouth.seen = q.Voice, time.Now()
		}
		mouth.mu.Unlock()
		if !mine {
			js(w, say{Quit: true})
			return
		}
		if q.Ev != "" {
			if q.Id > 0 {
				select {
				case mouthOut <- told{q.Id, q.Ev, q.Err}:
				default:
				}
			}
			js(w, map[string]bool{"ok": true})
			return
		}
		select {
		case s := <-mouthIn:
			js(w, s)
		case <-next:
			js(w, say{}) // it asks again and is then told to close
		case <-time.After(15 * time.Second):
			js(w, say{})
		case <-r.Context().Done():
		}
	})
	// Saathi's page asks for a text to be spoken; the answer comes when it is finished. Leaving early stops the voice.
	m.HandleFunc("/api/say", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Text string
			Vol  int
			Rate float64
		}
		if r.Method != "POST" || json.NewDecoder(io.LimitReader(r.Body, 16384)).Decode(&q) != nil {
			http.Error(w, "bad", 400)
			return
		}
		if mouthVoice() == "" {
			js(w, map[string]string{"err": "none"})
			return
		}
		mouthOne.Lock()
		defer mouthOne.Unlock()
		for len(mouthOut) > 0 {
			<-mouthOut
		}
		id := mouthSeq.Add(1)
		put := func(s say) {
			select {
			case mouthIn <- s:
			default:
			}
		}
		put(say{Id: id, Text: q.Text, Vol: q.Vol, Rate: q.Rate})
		late := time.After(3500 * time.Millisecond)
		end := time.After(8*time.Second + time.Duration(len([]rune(q.Text)))*160*time.Millisecond)
		begun := false
		for {
			select {
			case t := <-mouthOut:
				if t.id != id {
					continue
				}
				if t.ev == "start" {
					begun, late = true, nil
					continue
				}
				js(w, map[string]any{"err": t.err, "begun": begun})
				return
			case <-late:
				put(say{Id: id, Stop: true})
				js(w, map[string]any{"err": "late", "begun": false})
				return
			case <-end:
				put(say{Id: id, Stop: true})
				js(w, map[string]any{"err": "", "begun": begun})
				return
			case <-r.Context().Done():
				put(say{Id: id, Stop: true})
				return
			}
		}
	})
}
