# OffMusic

Pemutar musik offline-first untuk macOS dan iOS. Musik disimpan di perangkatmu sendiri — bukan di-stream dari server siapa pun.

---

## Kenapa proyek ini ada

Idenya lahir dari keresahan pribadi: berada di tempat tanpa sinyal — di laut, di pesawat — tapi tetap ingin mendengarkan musik. Aplikasi streaming langganan tidak banyak membantu begitu koneksi hilang .

Dari situ muncul keinginan untuk mendengarkan musik secara offline, tanpa harus terus terikat langganan bulanan. Koleksinya boleh terbatas — yang penting musiknya benar-benar tersimpan di perangkat sendiri dan bisa diputar kapan saja, ada sinyal atau tidak.

OffMusic dibangun dari premis itu: perpustakaan musik lokal, ditambah cara legal untuk mengisinya lewat rekaman berlisensi terbuka di [Internet Archive](https://archive.org) — tanpa iklan, tanpa langganan, tanpa syarat harus online.

---

## Apa yang bisa dilakukan

Dua fungsi inti:

1. **Perpustakaan lokal.** Arahkan ke folder musik di disk, aplikasi memindai, membaca metadata (judul, artis, album, sampul), lalu memutarnya — termasuk gapless untuk album live atau DJ mix yang tidak boleh ada jeda antar-track.
2. **Penemuan + unduhan legal.** Cari rekaman di Internet Archive — konser live, rilisan netlabel, piringan hitam lama — dan unduh yang berlisensi terbuka langsung ke perpustakaan yang sama.

Setelah diunduh, track dari Internet Archive **tidak dibedakan** dari file lokal. Satu perpustakaan, satu daftar lagu, tanpa tab "Online" terpisah.

Fitur lain yang sudah jalan: pencarian teks penuh (FTS5), playlist dengan urutan bisa diseret, antrian pemutaran, pemantauan folder otomatis (macOS), dan atribusi lisensi Creative Commons yang tampil di setiap track hasil unduhan — bukan formalitas, tapi kewajiban lisensinya.

Di iOS, pemutarannya juga menyatu dengan sistem: judul, artis, dan sampul muncul di **Layar Terkunci dan Pusat Kendali** lengkap dengan penggeser posisi, dan tombol di headset/AirPods/mobil ikut berfungsi — jadi musiknya bisa dikendalikan tanpa membuka aplikasinya, persis seperti aplikasi Musik bawaan.

### Mengimpor unduhan resmi SoundCloud di macOS

1. Buka **Temukan → SoundCloud**. Ketik judul atau nama artis, atau tempel tautan lagu, lalu pilih **Buka SoundCloud**.
2. Masuk di peramban. Gunakan **Download file** jika kreator [mengizinkan unduhan](https://help.soundcloud.com/hc/en-us/articles/115003448787-Downloading-tracks).
3. Kembali ke OffMusic, klik **Impor berkas**, lalu pilih satu atau beberapa berkas audio. OffMusic menyimpan salinannya di `~/Music/OffMusic/Impor` dan mempertahankan berkas asli. Musik tanpa tag album tetap muncul di **Semua Lagu**.

[Ketentuan API SoundCloud](https://developers.soundcloud.com/docs/api/terms-of-use) melarang aplikasi menyimpan audio dari API untuk pemutaran offline. Proses masuk dan unduhan dilakukan di situs SoundCloud. OffMusic membaca berkas lokal yang kamu pilih. Untuk unduhan langsung di aplikasi, gunakan **Temukan → Internet Archive**.

### Yang sengaja tidak dibangun

- **Streaming.** Semua pemutaran dari file di disk — tidak ada buffering atau adaptive bitrate.
- **Backend atau akun pengguna.** Murni lokal, tanpa sinkronisasi cloud.
- **Katalog komersial** (Spotify, Apple Music, dst.) — butuh perjanjian label yang di luar cakupan proyek ini.
- **Stream-ripping** dari platform seperti YouTube atau SoundCloud — melanggar hak cipta dan ToS mereka. Kalau butuh musik dari sumber tertutup, gunakan cara resmi platform tersebut; OffMusic hanya bekerja dengan audio yang sudah legal untuk diunduh.

---

## Struktur proyek

```
OffMusic/
├── schema.sql              # sumber kebenaran skema database (SQLite + FTS5)
├── OffMusic/                # aplikasi macOS (SwiftPM, bukan proyek Xcode)
│   ├── App/                 # entry point, DI container
│   ├── Design/               # tema warna, komponen bersama
│   ├── Views/                 # SwiftUI, murni presentasi
│   └── ViewModels/            # @Observable, satu per layar
├── iOSApp/                  # aplikasi iOS — sudah lengkap fiturnya, lihat catatan di bawah
├── Packages/                # empat paket Swift lintas-platform (macOS + iOS)
│   ├── ArchiveKit/           # klien Internet Archive — model domain, tanpa tahu soal database
│   ├── LibraryKit/            # database (GRDB), pemindaian folder, model Track/Album
│   ├── PlayerKit/              # AVAudioEngine, antrian pemutaran, gapless
│   └── DownloadKit/            # antrian unduhan, resume, retry dengan backoff
└── Scripts/                 # merakit .app dari hasil build SwiftPM
```

Aturan ketergantungan antar-paket searah, tidak boleh ada siklus:

```
App        →  PlayerKit, DownloadKit, ArchiveKit, LibraryKit
DownloadKit →  LibraryKit, ArchiveKit
PlayerKit   →  LibraryKit
ArchiveKit  →  (tidak bergantung apa pun)
LibraryKit  →  (hanya GRDB)
```

`ArchiveKit` sengaja tidak tahu apa-apa soal database — ia cuma mengembalikan model domain, dan `DownloadKit` yang memetakannya ke baris tabel. Batas ini yang membuat penambahan sumber musik baru nanti (Jamendo, Free Music Archive) cuma perlu satu file implementasi baru.

### Soal dua aplikasi

Aplikasi **macOS** yang dipelihara penuh. Aplikasi **iOS** awalnya dibangun untuk membuktikan `Packages/` benar-benar portabel — dan sudah berkembang jadi aplikasi dengan fitur setara: perpustakaan, pemutaran gapless, pencarian, playlist, penemuan Internet Archive, dan manajer unduhan, semuanya dengan tampilan sendiri yang menyesuaikan konvensi iOS (bar tab, lembar modal, geser-untuk-hapus) alih-alih meniru mentah tampilan macOS.

---

## Stack teknis

| Lapisan | Pilihan | Alasan singkat |
|---|---|---|
| Bahasa | Swift 6, strict concurrency | `macOS 14+` untuk aplikasi, `iOS 17+` untuk paket bersama |
| UI | SwiftUI | Native di kedua platform |
| Audio | `AVAudioEngine` + `AVAudioPlayerNode` | Gapless — `AVPlayer` menyisipkan jeda antar-track yang merusak rekaman live |
| Database | SQLite lewat [GRDB.swift](https://github.com/groue/GRDB.swift) | Skema ditulis tangan (FTS5, partial index, trigger) — di luar jangkauan SwiftData |
| Jaringan | `URLSession` async/await | Tanpa dependency pihak ketiga |
| Now Playing | `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` | Integrasi lockscreen & tombol media |

Kenapa native, bukan Electron/Tauri: gapless playback butuh kendali langsung ke buffer audio yang tidak tersedia lewat lapisan web.

---

## Menjalankan proyek

### macOS

```bash
swift build && ./Scripts/bundle-app.sh debug && open .build/debug/OffMusic.app
```

Aplikasi ini dibangun lewat SwiftPM, bukan target aplikasi Xcode — `Scripts/bundle-app.sh` yang membungkus binari jadi `.app` lengkap dengan `Info.plist` (tanpa itu macOS memperlakukannya sebagai proses baris perintah, tanpa menu bar).

### iOS

```bash
cd iOSApp
./Scripts/run-simulator.sh
```

Build, rakit `.app`, tanda tangani, pasang, dan jalankan otomatis di iOS Simulator. Untuk simulator tidak perlu `.xcodeproj` — `Package.swift` dibuka langsung, termasuk lewat Xcode kalau ingin pakai Preview Canvas.

Untuk iPhone fisik, tutup dulu jendela Xcode yang membuka `Package.swift`, lalu buka project ini, pilih skema `OffMusic` dan iPhone-nya, dan tekan Run:

```bash
open iOSApp/Device/OffMusicDevice.xcodeproj
```

### Menerapkan skema database

```bash
sqlite3 ~/Library/Application\ Support/OffMusic/library.db < schema.sql
```

---

## Menguji

```bash
# Aplikasi macOS, termasuk tautan SoundCloud dan impor audio lokal
swift test

# Potret tampilan macOS dengan koleksi contoh di memori
swift run OffMusic --snapshot /tmp/potret

# Satu paket
swift test --package-path Packages/PlayerKit

# Test yang menyentuh jaringan nyata (mati secara default)
OFFMUSIC_UJI_JARINGAN=1 swift test --package-path Packages/ArchiveKit
```

Uji memakai [swift-testing](https://github.com/swiftlang/swift-testing), bukan XCTest. Seluruh paket dijalankan dan lulus di kedua platform — macOS lewat `swift test`, iOS lewat `xcodebuild test -destination 'platform=iOS Simulator,...'`.

---

## Status

- [x] Skema database + migrasi
- [x] Klien Internet Archive (`ArchiveKit`)
- [x] Database & pemindaian perpustakaan lokal (`LibraryKit`)
- [x] Audio engine gapless (`PlayerKit`)
- [x] Manajer unduhan dengan retry (`DownloadKit`)
- [x] Aplikasi macOS — perpustakaan, penemuan, unduhan, playlist, pencarian, pemantauan folder
- [x] Aplikasi iOS — fitur setara macOS, tampilan disesuaikan konvensi iOS
- [x] Ikon aplikasi — [pilihan 3D dan flat](Assets/Icons/README.md), dirakit lewat `Scripts/make-icons.swift`
- [x] Layar Terkunci & Pusat Kendali di iOS (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`)
- [ ] Integrasi yang sama untuk macOS (tombol media di papan ketik) — belum dikerjakan
- [ ] ReplayGain (analisis kenyaringan) — belum dikerjakan

## Lisensi & atribusi

Sebagian besar audio di Internet Archive berlisensi Creative Commons. OffMusic menyimpan dan menampilkan kredit lisensi untuk setiap track hasil unduhan — item tanpa keterangan lisensi diperlakukan sebagai wajib atribusi, default paling aman.

Lisensi kode proyek ini sendiri belum ditentukan.
