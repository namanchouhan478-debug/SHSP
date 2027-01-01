/* Saathi - Arduino Uno
   Motor 1 (left-right) yellow wire -> pin 9
   Motor 2 (up-down)    yellow wire -> pin 10
   LCD 16x2 I2C: SDA -> A4, SCL -> A5, VCC -> 5V, GND -> GND
   Motor red wire goes to the charger +, NOT to the 5V of the Uno. Charger - and Uno GND are joined.
   No extra library is needed. */
#include <Wire.h>

const int PAN_MIN = 100, PAN_MAX = 1700, TILT_MIN = 300, TILT_MAX = 1500;   // degree x 10
long posP = 900, posT = 900, toP = 900, toT = 900;
byte lcd = 0;                       // 0 = LCD not found
char line[2][17] = {"SAATHI          ", "Getting ready   "};
char shown[2][17];
char buf[40]; byte n = 0;
unsigned long lastMsg = 0, lastStep = 0, lastLcd = 0; bool live = false;

// ---- motors: the pulse comes straight from Timer1, so they do not shake
unsigned int us(long d10) { return 600 + d10; }          // 0 degree = 600us, 180 degree = 2400us
void motorBegin() {
  TCCR1A = _BV(COM1A1) | _BV(COM1B1) | _BV(WGM11);
  TCCR1B = _BV(WGM13) | _BV(WGM12) | _BV(CS11);
  ICR1 = 39999; OCR1A = us(posP) * 2; OCR1B = us(posT) * 2;
  pinMode(9, OUTPUT); pinMode(10, OUTPUT);
}
long ease(long a, long b) {                              // start slowly, stop slowly
  long d = b - a; if (d == 0) return a;
  long s = d / 9; if (s > 28) s = 28; if (s < -28) s = -28;
  if (s == 0) s = d > 0 ? 1 : -1;
  return a + s;
}

// ---- LCD
void raw(byte b) { Wire.beginTransmission(lcd); Wire.write(b | 8); Wire.endTransmission(); }
void nib(byte b) { raw(b | 4); delayMicroseconds(1); raw(b & ~4); delayMicroseconds(45); }
void put(byte b, byte rs) { nib((b & 0xF0) | rs); nib((byte)(b << 4) | rs); }
void lcdBegin() {
  const byte A[] = {0x27, 0x3F, 0x26, 0x20};
  for (byte i = 0; i < 4; i++) { Wire.beginTransmission(A[i]); if (Wire.endTransmission() == 0) { lcd = A[i]; break; } }
  if (!lcd) return;
  delay(50); nib(0x30); delay(5); nib(0x30); delay(1); nib(0x30); nib(0x20);
  put(0x28, 0); put(0x0C, 0); put(0x06, 0); put(0x01, 0); delay(2);
  memset(shown, 0, sizeof shown);
}
void lcdShow() {
  if (!lcd) return;
  for (byte r = 0; r < 2; r++) if (memcmp(line[r], shown[r], 16)) {
    put(r ? 0xC0 : 0x80, 0); for (byte i = 0; i < 16; i++) put(line[r][i], 1);
    memcpy(shown[r], line[r], 16);
  }
}
void setLine(byte r, const char *s) { byte i = 0; for (; i < 16 && s[i]; i++) line[r][i] = s[i]; for (; i < 16; i++) line[r][i] = ' '; }

void run() {
  live = true; lastMsg = millis();
  if (buf[0] == '?') { Serial.print(F("SAATHI 1 LCD=")); Serial.println(lcd, HEX); }
  else if (buf[0] == 'M') { char *c = strchr(buf, ','); if (c) { toP = constrain(atol(buf + 1), PAN_MIN, PAN_MAX); toT = constrain(atol(c + 1), TILT_MIN, TILT_MAX); } }
  else if (buf[0] == 'L' && (buf[1] == '0' || buf[1] == '1')) setLine(buf[1] - '0', buf + 2);
}

void setup() {
  Serial.begin(115200); motorBegin(); Wire.begin();
#ifdef WIRE_HAS_TIMEOUT
  Wire.setWireTimeout(3000, true);
#endif
  lcdBegin(); lcdShow();
}
void loop() {
  while (Serial.available()) { char c = Serial.read(); if (c == '\n') { buf[n] = 0; if (n) run(); n = 0; } else if (c != '\r' && n < sizeof buf - 1) buf[n++] = c; }
  unsigned long t = millis();
  if (t - lastStep >= 20) { lastStep = t; posP = ease(posP, toP); posT = ease(posT, toT); OCR1A = us(posP) * 2; OCR1B = us(posT) * 2; }
  if (live && t - lastMsg > 10000) { live = false; toP = toT = 900; setLine(0, "SAATHI"); setLine(1, "Check PC cable"); }
  if (t - lastLcd >= 120 && !Serial.available()) { lastLcd = t; lcdShow(); }
}
