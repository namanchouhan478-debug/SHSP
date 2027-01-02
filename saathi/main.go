package main

import (
	"embed"
	"encoding/json"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

//go:embed web
var web embed.FS

//go:embed uno.bin
var unoBin []byte

// also changed from the build command
var ver = "3.9"

const addr = "127.0.0.1:8777"

var (
	dir   string
	beat  atomic.Int64
	quit  = make(chan struct{})
	once  sync.Once
	mu    sync.Mutex
	full  atomic.Bool
	build = "dev"
	ln    net.Listener
)

func stop() { once.Do(func() { close(quit) }) }

func dataDir() string {
	if d := os.Getenv("SAATHI_DIR"); d != "" {
		return d
	}
	b := os.Getenv("LOCALAPPDATA")
	if b == "" {
		b, _ = os.UserHomeDir()
	}
	return filepath.Join(b, "Saathi")
}

// write to a temporary file first, so that a power cut never leaves half a file
func saveFile(p string, b []byte) error {
	t := p + ".new"
	f, err := os.Create(t)
	if err != nil {
		return err
	}
	if _, err = f.Write(b); err == nil {
		err = f.Sync()
	}
	f.Close()
	if err != nil {
		return err
	}
	if old, e := os.ReadFile(p); e == nil && len(old) > 2 {
		os.WriteFile(p+".bak", old, 0600)
	}
	return os.Rename(t, p)
}
func loadFile(p string) []byte {
	for _, f := range []string{p, p + ".bak"} {
		if b, e := os.ReadFile(f); e == nil && json.Valid(b) {
			return b
		}
	}
	return []byte("{}")
}

func js(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}

// only this computer's own Saathi page may talk to the program
func guard(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		o := r.Header.Get("Origin")
		if r.Host != addr || (o != "" && o != "http://"+addr) || (r.Method == "POST" && r.Header.Get("X-Saathi") != "1") {
			http.Error(w, "no", 403)
			return
		}
		w.Header().Set("Cache-Control", "no-cache")
		h.ServeHTTP(w, r)
	})
}

func serve(l net.Listener) {
	m := http.NewServeMux()
	sub, _ := fs.Sub(web, "web")
	m.Handle("/", http.FileServer(http.FS(sub)))
	p := filepath.Join(dir, "data.json")
	m.HandleFunc("/api/data", func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		if r.Method == "POST" {
			b, err := io.ReadAll(io.LimitReader(r.Body, 20<<20))
			if err != nil || !json.Valid(b) {
				http.Error(w, "bad", 400)
				return
			}
			if err = saveFile(p, b); err != nil {
				log.Println("save:", err)
				http.Error(w, err.Error(), 500)
				return
			}
			js(w, map[string]bool{"ok": true})
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write(loadFile(p))
	})
	m.HandleFunc("/api/state", func(w http.ResponseWriter, r *http.Request) {
		t := time.Now().UnixMilli()
		q := r.URL.Query()
		if q.Get("p") == "1" { // asked by Saathi's own page
			beat.Store(t)
			upOff.Store(q.Get("u") == "0")
			mouthWant.Store(q.Get("m") == "1")
			if q.Get("q") != "1" {
				quiet.Store(0)
			} else if quiet.Load() == 0 {
				quiet.Store(t)
			}
			if q.Get("r") == "1" {
				markReady()
			}
		}
		um, uv := upGet()
		u := uno.status()
		js(w, map[string]any{"ver": ver, "uno": u.port, "lcd": u.lcd, "msg": u.msg, "flash": u.flash, "auto": autoGet(), "dir": dir, "flashing": u.busy, "ready": ready.Load(), "up": um, "new": uv, "mouth": mouthVoice()})
	})
	m.HandleFunc("/api/uno", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			P, T   *float64
			L0, L1 *string
		}
		if r.Method != "POST" || json.NewDecoder(io.LimitReader(r.Body, 4096)).Decode(&q) != nil {
			http.Error(w, "bad", 400)
			return
		}
		uno.set(q.P, q.T, q.L0, q.L1)
		js(w, map[string]bool{"ok": true})
	})
	m.HandleFunc("/api/flash", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "POST" {
			uno.askFlash()
			js(w, map[string]bool{"ok": true})
		}
	})
	m.HandleFunc("/api/auto", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "POST" {
			e := autoSet(r.URL.Query().Get("on") == "1")
			s := ""
			if e != nil {
				s = e.Error()
			}
			js(w, map[string]any{"auto": autoGet(), "err": s})
		}
	})
	m.HandleFunc("/api/update", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "POST" {
			select {
			case poke <- true:
			default:
			}
			js(w, map[string]bool{"ok": true})
		}
	})
	mouthRoutes(m)
	m.HandleFunc("/api/quit", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "POST" {
			js(w, map[string]bool{"ok": true})
			go func() { time.Sleep(400 * time.Millisecond); stop() }()
		}
	})
	log.Println(http.Serve(l, guard(m)))
}

// the version of the Saathi that already runs on this computer, if any
func taken() string {
	c := http.Client{Timeout: 3 * time.Second}
	r, e := c.Get("http://" + addr + "/api/state")
	if e != nil {
		return ""
	}
	defer r.Body.Close()
	var s struct{ Ver string }
	json.NewDecoder(r.Body).Decode(&s)
	return s.Ver
}

func openPage(kiosk bool) *exec.Cmd {
	u := "http://" + addr + "/"
	b := browser()
	if b == "" {
		return nil
	}
	a := []string{"--user-data-dir=" + filepath.Join(dir, "chrome"), "--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required",
		"--disable-background-timer-throttling", "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows", "--hide-crash-restore-bubble", "--disable-features=Translate"}
	if x := os.Getenv("SAATHI_CHROME"); x != "" {
		a = append(a, strings.Fields(x)...)
	}
	if kiosk {
		a = append(a, "--kiosk")
	} else {
		a = append(a, "--start-maximized")
	}
	c := exec.Command(b, append(a, "--app="+u)...)
	if c.Start() != nil {
		return nil
	}
	return c
}

func main() {
	dir = dataDir()
	os.MkdirAll(dir, 0700)
	lp := filepath.Join(dir, "saathi.log")
	if s, e := os.Stat(lp); e == nil && s.Size() > 1<<20 {
		os.Rename(lp, lp+".old")
	}
	if f, e := os.OpenFile(lp, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600); e == nil {
		log.SetOutput(f)
	}
	args := os.Args[1:]
	if len(args) > 0 && args[0] == "-ver" {
		os.Stdout.WriteString(ver)
		return
	}
	auto := len(args) > 0 && args[0] == "-auto"
	log.Println("Saathi", ver, build, "auto:", auto)
	if install(args) || checkTrial(args) {
		return
	}
	l, err := net.Listen("tcp", addr)
	for i := 0; err != nil && i < 12 && taken() == ""; i++ { // the program before us is still closing
		time.Sleep(700 * time.Millisecond)
		l, err = net.Listen("tcp", addr)
	}
	if err != nil {
		// already running: just bring the page up again
		if taken() != "" {
			openPage(false)
			return
		}
		alert("Saathi did not start. Restart the computer and open it again.\n\n" + err.Error())
		return
	}
	ln = l
	go serve(l)
	go updateLoop()
	go uno.loop()
	go mouthLoop()
	defer mouthKill()
	if browser() == "" {
		alert("Google Chrome was not found on this computer. Install Chrome first, then open Saathi.")
		return
	}
	go keepAwake()
	var opened []time.Time // how often the page had to be opened again
	for {
		beat.Store(time.Now().UnixMilli())
		c := openPage(auto)
		if c == nil {
			alert("Chrome could not be opened.")
			return
		}
		done := make(chan struct{})
		var crashed atomic.Bool
		go func() { crashed.Store(c.Wait() != nil); close(done) }()
		again, tick := auto, time.Now()
		t := time.NewTicker(5 * time.Second)
	wait:
		for {
			select {
			case <-quit:
				killTree(c)
				time.Sleep(300 * time.Millisecond)
				log.Println("closed")
				return
			case v := <-swap:
				killTree(c)
				mouthWant.Store(false)
				mouthKill()
				log.Println("changing to version", v)
				uno.halt()
				ln.Close()
				time.Sleep(1500 * time.Millisecond)
				doSwap(v, args)
				return
			case <-done:
				// Chrome may hand the page to a copy that was already open: stay as long as the page talks to us
				for time.Now().UnixMilli()-beat.Load() < 9000 {
					select {
					case <-quit:
						return
					case <-time.After(500 * time.Millisecond):
					}
				}
				again = again || crashed.Load()
				break wait
			case <-t.C:
				// the computer slept: give the page time to wake up before we call it stuck
				if n := time.Now(); n.Round(0).Sub(tick.Round(0)) > 25*time.Second {
					beat.Store(n.UnixMilli())
				}
				tick = time.Now()
				if time.Now().UnixMilli()-beat.Load() > 90000 {
					log.Println("the page got stuck, opening it again")
					again = true
					beat.Store(time.Now().UnixMilli())
					killTree(c)
				}
			}
		}
		t.Stop()
		for len(opened) > 0 && time.Since(opened[0]) > time.Hour {
			opened = opened[1:]
		}
		if !again || !auto && len(opened) > 4 {
			log.Println("window closed")
			return
		}
		opened = append(opened, time.Now())
		log.Println("the page closed, opening it again")
		select {
		case <-quit:
			return
		case <-time.After(4 * time.Second):
		}
	}
}
