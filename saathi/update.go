package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Saathi keeps itself up to date. New versions come only from the school's own GitHub page, over https.
// A new version must load its page and its face engine within 4 minutes, otherwise the old one comes back.

type manifest struct {
	Ver    string `json:"ver"`
	Sha256 string `json:"sha256"`
	Size   int64  `json:"size"`
}
type trial struct {
	Ver, From string
	Tries     int
}

var (
	ready   atomic.Bool  // the page says: everything loaded
	quiet   atomic.Int64 // since when nobody is using Saathi (0 = in use)
	upOff   atomic.Bool
	poke    = make(chan bool, 1)
	swap    = make(chan string, 1)
	upMu    sync.Mutex
	upMsg   string
	justUp  string
	verRe   = regexp.MustCompile(`^\d{1,3}(\.\d{1,3}){1,2}$`)
	shaRe   = regexp.MustCompile(`^[0-9a-f]{64}$`)
	release = build != "dev"
)

func upSay(s string) {
	upMu.Lock()
	if upMsg != s {
		log.Println("update:", s)
	}
	upMsg = s
	upMu.Unlock()
}
func upGet() (string, string) { upMu.Lock(); defer upMu.Unlock(); return upMsg, justUp }

func newer(a, b string) bool {
	x, y := strings.Split(a, "."), strings.Split(b, ".")
	for i := 0; i < 3; i++ {
		var p, q int
		if i < len(x) {
			p, _ = strconv.Atoi(x[i])
		}
		if i < len(y) {
			q, _ = strconv.Atoi(y[i])
		}
		if p != q {
			return p > q
		}
	}
	return false
}
func same(a, b string) bool {
	x, e := os.Stat(a)
	y, f := os.Stat(b)
	return e == nil && f == nil && os.SameFile(x, y)
}
func in(n string) string { return filepath.Join(dir, n) }
func readTxt(n string) string {
	b, _ := os.ReadFile(in(n))
	return strings.TrimSpace(string(b))
}
func me() string { m, _ := os.Executable(); return m }

// rename, trying for a few seconds: Windows holds a program file a moment after it closes
func move(a, b string) (e error) {
	for i := 0; i < 20; i++ {
		os.Remove(b)
		if e = os.Rename(a, b); e == nil {
			return nil
		}
		time.Sleep(300 * time.Millisecond)
	}
	return e
}

// Saathi.exe opened from a download folder: put it in its own place and run it from there.
func install(args []string) bool {
	if !release || same(me(), installed()) {
		return false
	}
	_, missing := os.Stat(installed())
	if missing != nil || newer(ver, readTxt("ver.txt")) {
		c := http.Client{Timeout: 3 * time.Second}
		if q, e := http.NewRequest("POST", "http://"+addr+"/api/quit", nil); e == nil { // an older Saathi that is open makes way
			q.Header.Set("X-Saathi", "1")
			if r, e := c.Do(q); e == nil {
				r.Body.Close()
				time.Sleep(3 * time.Second)
			}
		}
		b, e := os.ReadFile(me())
		if e == nil {
			e = os.WriteFile(in("Saathi.next.exe"), b, 0700)
		}
		if e == nil {
			if missing == nil {
				if e = move(installed(), in("Saathi.old.exe")); e != nil {
					log.Println("install:", e)
				}
			}
			e = move(in("Saathi.next.exe"), installed())
		}
		if e != nil {
			log.Println("install:", e)
			return false // run from here this time
		}
		os.WriteFile(in("ver.txt"), []byte(ver), 0600)
		os.Remove(in("trial.json"))
		log.Println("installed", ver)
	}
	return exec.Command(installed(), args...).Start() == nil
}

// an update that never came up properly (also after a power cut): go back to the old version
func checkTrial(args []string) bool {
	var t trial
	b, e := os.ReadFile(in("trial.json"))
	if e != nil || json.Unmarshal(b, &t) != nil || t.Ver != ver {
		return false
	}
	t.Tries++
	if t.Tries < 4 {
		b, _ = json.Marshal(t)
		os.WriteFile(in("trial.json"), b, 0600)
		return false
	}
	log.Println("version", ver, "did not start well 3 times: going back to", t.From)
	return goBack(t.Ver) && exec.Command(installed(), args...).Start() == nil
}
func goBack(bad string) bool {
	if _, e := os.Stat(in("Saathi.old.exe")); e != nil {
		return false
	}
	os.WriteFile(in("bad.txt"), []byte(bad), 0600)
	os.Remove(in("trial.json"))
	if e := move(installed(), in("Saathi.bad.exe")); e != nil {
		log.Println("back:", e)
		return false
	}
	if e := move(in("Saathi.old.exe"), installed()); e != nil {
		log.Println("back:", e)
		os.Rename(in("Saathi.bad.exe"), installed())
		return false
	}
	return true
}

// the page is up: this version is good
func markReady() {
	if ready.Swap(true) {
		return
	}
	log.Println("ready")
	if !release {
		return
	}
	os.WriteFile(in("ver.txt"), []byte(ver), 0600)
	if _, e := os.Stat(in("trial.json")); e == nil {
		os.Remove(in("trial.json"))
		upMu.Lock()
		justUp = ver
		upMu.Unlock()
		log.Println("update to", ver, "is good")
	}
}

func get(u string, max int64, d time.Duration) ([]byte, error) {
	c := http.Client{Timeout: d}
	r, e := c.Get(u)
	if e != nil {
		return nil, e
	}
	defer r.Body.Close()
	if r.StatusCode != 200 {
		return nil, errors.New("HTTP " + strconv.Itoa(r.StatusCode))
	}
	b, e := io.ReadAll(io.LimitReader(r.Body, max+1))
	if e == nil && int64(len(b)) > max {
		e = errors.New("file too big")
	}
	return b, e
}

func fetchNew() (string, error) {
	b, e := get(upBase()+"saathi.json", 4096, 20*time.Second)
	if e != nil {
		return "", e
	}
	var m manifest
	if json.Unmarshal(b, &m) != nil || !verRe.MatchString(m.Ver) || !shaRe.MatchString(m.Sha256) || m.Size < 1<<20 || m.Size > 120<<20 {
		return "", errors.New("the update list is not readable")
	}
	if !newer(m.Ver, ver) {
		return "", nil
	}
	if readTxt("bad.txt") == m.Ver {
		return "", errors.New("version " + m.Ver + " did not work here, waiting for the next one")
	}
	upSay("Downloading version " + m.Ver + "...")
	if b, e = get(upBase()+"Saathi.exe", m.Size, 20*time.Minute); e != nil {
		return "", e
	}
	h := sha256.Sum256(b)
	if int64(len(b)) != m.Size || hex.EncodeToString(h[:]) != m.Sha256 {
		return "", errors.New("the download was not complete, will try again")
	}
	n := in("Saathi.next.exe")
	if e = os.WriteFile(n, b, 0700); e != nil {
		return "", e
	}
	o, e := verOf(n) // does it run on this computer at all?
	if e != nil || o != m.Ver {
		os.Remove(n)
		return "", errors.New("the new version does not run on this computer")
	}
	return m.Ver, nil
}
func verOf(p string) (string, error) {
	c := exec.Command(p, "-ver")
	t := time.AfterFunc(60*time.Second, func() {
		if c.Process != nil {
			c.Process.Kill()
		}
	})
	defer t.Stop()
	o, e := c.Output()
	return strings.TrimSpace(string(o)), e
}

func updateLoop() {
	if !release || !same(me(), installed()) {
		upSay("Version " + ver)
		return
	}
	upSay("Version " + ver)
	wait := upFirst
	for {
		now := false
		select {
		case now = <-poke:
		case <-time.After(wait):
		}
		wait = upEvery
		if upOff.Load() && !now {
			upSay("Version " + ver + ". Automatic update is off.")
			continue
		}
		if now {
			upSay("Checking...")
		}
		v, e := fetchNew()
		if e != nil {
			upSay("Version " + ver + ". Update check: " + e.Error())
			continue
		}
		if v == "" {
			upSay("Version " + ver + " is the newest. Checked " + time.Now().Format("3:04 PM"))
			continue
		}
		upSay("Version " + v + " is ready. It will start when nobody is using Saathi.")
		for !now {
			q := quiet.Load()
			if q > 0 && time.Now().UnixMilli()-q > upQuiet.Milliseconds() {
				break
			}
			select {
			case now = <-poke:
			case <-time.After(time.Second):
			}
		}
		upSay("Starting version " + v + "...")
		swap <- v
		return
	}
}

// the old program stays awake until the new one is really up
func doSwap(v string, args []string) {
	defer log.Println("old program closed")
	if b, e := os.ReadFile(in("data.json")); e == nil {
		os.WriteFile(in("data.before-update.json"), b, 0600)
	}
	b, _ := json.Marshal(trial{Ver: v, From: ver})
	os.WriteFile(in("trial.json"), b, 0600)
	back := func() {
		if exec.Command(installed(), args...).Start() != nil {
			log.Println("could not start again")
		}
	}
	if e := move(installed(), in("Saathi.old.exe")); e != nil {
		log.Println("swap:", e)
		os.Remove(in("trial.json"))
		back()
		return
	}
	if e := move(in("Saathi.next.exe"), installed()); e != nil {
		log.Println("swap:", e)
		os.Remove(in("trial.json"))
		os.Rename(in("Saathi.old.exe"), installed())
		back()
		return
	}
	c := exec.Command(installed(), args...)
	if e := c.Start(); e == nil {
		gone := make(chan struct{})
		go func() { c.Wait(); close(gone) }()
		h := http.Client{Timeout: 3 * time.Second}
		end := time.Now().Add(upTrial)
	w:
		for time.Now().Before(end) {
			select {
			case <-gone:
				log.Println("the new version closed by itself")
				break w
			case <-time.After(2 * time.Second):
			}
			if r, e := h.Get("http://" + addr + "/api/state"); e == nil {
				var s struct {
					Ver   string
					Ready bool
				}
				json.NewDecoder(r.Body).Decode(&s)
				r.Body.Close()
				if s.Ver == v && s.Ready {
					return
				}
			}
		}
		killTree(c)
		<-gone
	} else {
		log.Println("swap start:", e)
	}
	log.Println("version", v, "did not come up: going back to", ver)
	goBack(v)
	back()
}
