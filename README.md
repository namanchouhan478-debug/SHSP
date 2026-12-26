# SHSP App (Saraswati High School Pirjhalar)

APK banane ka tarika (Android Studio ki zaroorat nahi):

1. github.com par naya repository banao (Private rakh sakte ho).
2. Is folder ki saari files upload karo (`.github` folder ke saath).
3. Repository mein **Actions** tab kholo. Build apne aap chalega (2-5 minute).
   Agar na chale to "Build SHSP APK" -> **Run workflow** dabao.
4. Build poora hone par us run par click karo, neeche **Artifacts** mein `SHSP-apk` download karo.
5. Zip kholo, `app-debug.apk` ko phone mein bhejo aur install karo
   (pehli baar "Install from unknown sources" allow karna padega).

HTML badalni ho to `app/src/main/assets/index.html` replace karke dobara upload/commit karo.

## Windows (PC) app

Push karte hi "Build SHSP Windows App" bhi chalta hai. **Actions** mein run kholo,
**Artifacts -> SHSP-windows** download karo:
- `SHSP-portable.exe` : bina install ke seedha double-click se chalta hai
- `SHSP-Setup.exe`    : install karke Desktop shortcut milta hai

HTML ek hi jagah badalni hai: `app/src/main/assets/index.html` (phone aur PC dono ke liye).

## SHSP Developer app (`dev/`)

A separate app for the developer login only: schools, money, demo list and app errors. One page in `dev/web/index.html`, packed for Android (`dev/android`) and Windows (`dev/desktop`) by `.github/workflows/build-dev.yml`. Changes in `dev/` do not make a new school app.
