package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var (
	k32    = syscall.NewLazyDLL("kernel32.dll")
	a32    = syscall.NewLazyDLL("advapi32.dll")
	u32    = syscall.NewLazyDLL("user32.dll")
	setDCB = k32.NewProc("SetCommState")
	getDCB = k32.NewProc("GetCommState")
	setTO  = k32.NewProc("SetCommTimeouts")
	purge  = k32.NewProc("PurgeComm")
	esc    = k32.NewProc("EscapeCommFunction")
	qdd    = k32.NewProc("QueryDosDeviceW")
	regSet = a32.NewProc("RegSetKeyValueW")
	regDel = a32.NewProc("RegDeleteKeyValueW")
	regGet = a32.NewProc("RegGetValueW")
	msgbox = u32.NewProc("MessageBoxW")
	awake  = k32.NewProc("SetThreadExecutionState")
)

func w(s string) *uint16 { p, _ := syscall.UTF16PtrFromString(s); return p }
func alert(s string) {
	msgbox.Call(0, uintptr(unsafe.Pointer(w(s))), uintptr(unsafe.Pointer(w("Saathi"))), 0x40)
}

type dcb struct {
	Len, Baud, Flags         uint32
	_, XonLim, XoffLim       uint16
	Size, Parity, Stop       byte
	Xon, Xoff, Err, Eof, Evt byte
	_                        uint16
}
type com struct{ h syscall.Handle }

func openPort(n string) (port, error) {
	h, e := syscall.CreateFile(w(`\\.\`+n), syscall.GENERIC_READ|syscall.GENERIC_WRITE, 0, nil, syscall.OPEN_EXISTING, 0, 0)
	if e != nil {
		return nil, e
	}
	d := dcb{}
	d.Len = uint32(unsafe.Sizeof(d))
	getDCB.Call(uintptr(h), uintptr(unsafe.Pointer(&d)))
	d.Baud, d.Size, d.Parity, d.Stop = 115200, 8, 0, 0
	d.Flags = 1 | 1<<4 | 1<<12 // binary, DTR on, RTS on, no flow control
	if r, _, e := setDCB.Call(uintptr(h), uintptr(unsafe.Pointer(&d))); r == 0 {
		syscall.CloseHandle(h)
		return nil, e
	}
	to := [5]uint32{20, 0, 20, 0, 1500} // a read waits at most 20 ms
	setTO.Call(uintptr(h), uintptr(unsafe.Pointer(&to)))
	return &com{h}, nil
}
func (c *com) Read(b []byte) (int, error) {
	var n uint32
	e := syscall.ReadFile(c.h, b, &n, nil)
	return int(n), e
}
func (c *com) Write(b []byte) (int, error) {
	var n uint32
	e := syscall.WriteFile(c.h, b, &n, nil)
	if e == nil && int(n) < len(b) {
		e = errors.New("could not write")
	}
	return int(n), e
}
func (c *com) Close() error { return syscall.CloseHandle(c.h) }
func (c *com) Drain()       { purge.Call(uintptr(c.h), 0x0008) }
func (c *com) DTR(on bool) {
	a, b := uintptr(6), uintptr(4)
	if on {
		a, b = 5, 3
	}
	esc.Call(uintptr(c.h), a)
	esc.Call(uintptr(c.h), b)
}

// USB boards only: bluetooth, modem and printer ports are left alone
func listPorts() []string {
	var usb, other []string
	buf := make([]uint16, 512)
	for i := 1; i <= 64; i++ {
		n := "COM" + strconv.Itoa(i)
		r, _, _ := qdd.Call(uintptr(unsafe.Pointer(w(n))), uintptr(unsafe.Pointer(&buf[0])), 512)
		if r == 0 {
			continue
		}
		t := strings.ToUpper(syscall.UTF16ToString(buf))
		switch {
		case strings.Contains(t, "BTH"), strings.Contains(t, "MODEM"), strings.Contains(t, "PRINT"):
		case strings.Contains(t, "USB"), strings.Contains(t, "VCP"), strings.Contains(t, "SILAB"), strings.Contains(t, "PROLIFIC"):
			usb = append(usb, n)
		case i > 2:
			other = append(other, n)
		}
	}
	return append(usb, other...)
}

func upBase() string {
	return "https://github.com/namanchouhan478-debug/SHSP/releases/download/saathi-latest/"
}

const upFirst, upEvery, upQuiet, upTrial = 90 * time.Second, 30 * time.Minute, 60 * time.Second, 4 * time.Minute

const hkcu = 0x80000001
const runKey = `Software\Microsoft\Windows\CurrentVersion\Run`

func installed() string { return filepath.Join(dir, "Saathi.exe") }
func autoGet() bool {
	r, _, _ := regGet.Call(hkcu, uintptr(unsafe.Pointer(w(runKey))), uintptr(unsafe.Pointer(w("Saathi"))), 2, 0, 0, 0)
	return r == 0
}
func autoSet(on bool) error {
	k, n := uintptr(unsafe.Pointer(w(runKey))), uintptr(unsafe.Pointer(w("Saathi")))
	if !on {
		regDel.Call(hkcu, k, n)
		return nil
	}
	me, e := os.Executable()
	if e != nil {
		return e
	}
	if !strings.EqualFold(me, installed()) { // keep a copy where nobody deletes it by mistake
		b, e := os.ReadFile(me)
		if e != nil {
			return e
		}
		if e = os.WriteFile(installed(), b, 0700); e != nil {
			return e
		}
	}
	v, _ := syscall.UTF16FromString(`"` + installed() + `" -auto`)
	if r, _, _ := regSet.Call(hkcu, k, n, 1, uintptr(unsafe.Pointer(&v[0])), uintptr(len(v)*2)); r != 0 {
		return syscall.Errno(r)
	}
	return nil
}

func browser() string {
	if b := os.Getenv("SAATHI_BROWSER"); b != "" {
		return b
	}
	if b := program(`Google\Chrome\Application\chrome.exe`); b != "" {
		return b
	}
	return edge()
}
func edge() string { return program(`Microsoft\Edge\Application\msedge.exe`) }
func program(t string) string {
	for _, e := range []string{"ProgramFiles", "ProgramFiles(x86)", "ProgramW6432", "LOCALAPPDATA"} {
		if b := os.Getenv(e); b != "" {
			if _, x := os.Stat(filepath.Join(b, t)); x == nil {
				return filepath.Join(b, t)
			}
		}
	}
	return ""
}

// puts the speaking window outside the screen and takes it off the taskbar. It stays open: a hidden window may be put to sleep.
func hideMouth() {
	find, move := u32.NewProc("FindWindowW"), u32.NewProc("SetWindowPos")
	get, set := u32.NewProc("GetWindowLongPtrW"), u32.NewProc("SetWindowLongPtrW")
	t, _ := syscall.UTF16PtrFromString("Saathi voice")
	ex := ^uintptr(19) // GWL_EXSTYLE, -20
	for i := 0; i < 100; i++ {
		time.Sleep(200 * time.Millisecond)
		h, _, _ := find.Call(0, uintptr(unsafe.Pointer(t)))
		if h == 0 {
			continue
		}
		s, _, _ := get.Call(h, ex)
		set.Call(h, ex, s&^0x40000|0x80|0x08000000)
		off := -4000
		move.Call(h, 1, uintptr(off), uintptr(off), 0, 0, 0x1|0x10|0x20)
		return
	}
}

// stops only the browser window that Saathi itself opened
func killTree(c *exec.Cmd) {
	k := exec.Command("taskkill", "/T", "/F", "/PID", strconv.Itoa(c.Process.Pid))
	k.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	k.Run()
}

// Windows does not go to sleep by itself while Saathi runs (the screen may still turn off at night)
func keepAwake() {
	runtime.LockOSThread()
	for {
		awake.Call(0x80000001) // ES_CONTINUOUS | ES_SYSTEM_REQUIRED
		time.Sleep(10 * time.Minute)
	}
}
