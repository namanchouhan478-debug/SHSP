package main

import (
	"log"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

// for testing on Linux only
func alert(s string) { log.Println("ALERT", s); println(s) }

type tty struct{ fd int }

func openPort(n string) (port, error) {
	fd, e := syscall.Open(n, syscall.O_RDWR|syscall.O_NOCTTY|syscall.O_NONBLOCK, 0)
	if e != nil {
		return nil, e
	}
	var t syscall.Termios
	syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), syscall.TCGETS, uintptr(unsafe.Pointer(&t)))
	t.Iflag, t.Oflag, t.Lflag = 0, 0, 0
	t.Cflag = syscall.CS8 | syscall.CREAD | syscall.CLOCAL | syscall.B115200
	syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), syscall.TCSETS, uintptr(unsafe.Pointer(&t)))
	return &tty{fd}, nil
}
func (c *tty) Read(b []byte) (int, error) {
	n, e := syscall.Read(c.fd, b)
	if e == syscall.EAGAIN || n < 0 {
		time.Sleep(5 * time.Millisecond)
		return 0, nil
	}
	return n, e
}
func (c *tty) Write(b []byte) (int, error) { return syscall.Write(c.fd, b) }
func (c *tty) Close() error                { return syscall.Close(c.fd) }
func (c *tty) Drain() {
	b := make([]byte, 999)
	for {
		n, _ := syscall.Read(c.fd, b)
		if n <= 0 {
			return
		}
	}
}
func (c *tty) DTR(on bool) {
	if r := os.Getenv("SAATHI_RESET"); r != "" && !on {
		os.WriteFile(r, []byte("1"), 0600)
	}
}
func listPorts() []string { return strings.Fields(os.Getenv("SAATHI_PORT")) }

var au bool

func autoGet() bool         { return au }
func autoSet(on bool) error { au = on; return nil }
func browser() string       { return os.Getenv("SAATHI_BROWSER") }
func killTree(c *exec.Cmd)  { c.Process.Kill() }

func installed() string { return dir + "/Saathi.exe" }
func upBase() string    { return os.Getenv("SAATHI_UP") }

var upFirst, upEvery, upQuiet, upTrial = envD("UP_FIRST", 3), envD("UP_EVERY", 5), envD("UP_QUIET", 3), envD("UP_TRIAL", 120)

func envD(n string, d int) time.Duration {
	if x, e := time.ParseDuration(os.Getenv(n)); e == nil {
		return x
	}
	return time.Duration(d) * time.Second
}

func edge() string { return os.Getenv("SAATHI_EDGE") }
func hideMouth()   {}

func keepAwake() {}
