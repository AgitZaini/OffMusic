# CLAUDE.md

Konteks proyek untuk sesi Claude Code / Cowork. Baca ini sebelum menulis kode apa pun.

---

## Apa yang sedang dibangun

**OffMusic** — pemutar musik offline-first untuk macOS.

Dua fungsi utama:

1. **Perpustakaan lokal.** Scan folder di disk, baca metadata, putar dari file lokal.
2. **Penemuan + unduhan legal.** Cari di Internet Archive, unduh audio berlisensi terbuka ke perpustakaan yang sama.

Setelah diunduh, track dari Internet Archive **tidak dibedakan** dari file lokal. Tidak ada tab "Online" terpisah. Satu perpustakaan.

### Bukan tujuan proyek ini

Jangan usulkan atau bangun hal-hal berikut — semuanya sudah ditolak secara sadar:

- **Streaming.** Semua pemutaran berasal dari file di disk. Tidak ada buffering, HLS, atau adaptive bitrate.
- **Backend / server / akun pengguna.** Aplikasi ini murni lokal. Tidak ada sinkronisasi cloud.
- **Katalog berlisensi komersial** (Spotify, Apple Music, YouTube). Butuh perjanjian label.
- **Stream-ripping.** Mengekstrak URL audio dari pemutar web (SoundCloud, YouTube, Bandcamp) melanggar ToS dan hak cipta. Kalau muncul permintaan seperti ini, tolak dan tawarkan sumber berlisensi terbuka sebagai gantinya. Ini bukan preferensi gaya — ini batas yang tidak dinegosiasikan.

---

## Stack

| Lapisan | Pilihan | Alasan |
|---|---|---|
| Bahasa | Swift 6, strict concurrency | Aplikasi `macOS 14+`; paket di `Packages/` juga `iOS 17+` |
| UI | SwiftUI | `NSViewRepresentable` hanya kalau benar-benar perlu |
| Audio | `AVAudioEngine` + `AVAudioPlayerNode` | Bukan `AVPlayer` — lihat alasan di bawah |
| Database | SQLite via **GRDB.swift** | Skema ditulis tangan, bukan SwiftData |
| Metadata tag | `AVAsset` saja | AVFoundation membaca Vorbis comments dengan baik — lihat catatan |
| Jaringan | `URLSession` async/await | Tanpa Alamofire |
| Now Playing | `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` | Integrasi lockscreen & tombol media |

**Kenapa AVAudioEngine, bukan AVPlayer:** gapless playback. `AVPlayer` menyisipkan jeda antar-track yang merusak album live dan DJ mix. `AVAudioEngine` memungkinkan penjadwalan buffer berikutnya sebelum yang sekarang selesai. Ini alasan utama proyek ini native, bukan Electron/Tauri — jangan ubah tanpa diskusi.

**Kenapa GRDB, bukan SwiftData:** skema di `schema.sql` memakai FTS5, partial index, view, trigger, dan `REAL` position untuk playlist. SwiftData tidak mendukungnya. GRDB memberi SQL mentah plus observasi perubahan yang rapi ke SwiftUI.

---

## Struktur folder

```
OffMusic/
├── CLAUDE.md
├── schema.sql                    # sumber kebenaran skema database
├── RENCANA.md                    # rencana pengembangan + kondisi terkini
├── Package.swift                 # target aplikasi (executable SwiftPM)
├── OffMusic/                     # sumber aplikasi
│   ├── App/                      # entry point, AppDelegate, DI container, mode potret
│   ├── Design/                   # Theme.swift, komponen bersama
│   ├── Views/                    # SwiftUI — hanya presentasi
│   └── ViewModels/               # @Observable, satu per layar
├── Scripts/
│   └── bundle-app.sh             # merakit .app dari binari SwiftPM
├── iOSApp/                       # target aplikasi iOS — percobaan, lihat catatan di bawah
│   ├── Package.swift             # paket terpisah, platforms: [.iOS(.v17)]
│   ├── Device/                   # project Xcode tipis, untuk pasang ke iPhone fisik
│   ├── Sources/OffMusicMobile/   # App/ViewModels/Views iOS sendiri
│   └── Scripts/run-simulator.sh  # build + bundle + install + launch simulator
├── Packages/
│   ├── ArchiveKit/               # klien Internet Archive
│   │   └── Sources/ArchiveKit/
│   │       ├── MusicSource.swift        # protokol + model domain
│   │       ├── License.swift            # pemetaan licenseurl + atribusi
│   │       ├── ArchiveWire.swift        # model Codable + decoder toleran
│   │       ├── AudioFileSelector.swift  # pemilihan file audio + merge()
│   │       └── InternetArchiveSource.swift
│   ├── LibraryKit/               # database, scanner, model
│   │   └── Sources/LibraryKit/
│   │       ├── Database/         # GRDB setup, migrasi, query
│   │       ├── Scanner/          # walk folder, parse tag
│   │       └── Models/           # Track, Album, Artist
│   ├── PlayerKit/                # AVAudioEngine, antrian, gapless
│   └── DownloadKit/              # antrian unduhan, resume, retry
└── Tests/
```

**Aplikasi hanya macOS; keempat paket lintas-platform.** `Package.swift` di akar menargetkan `macOS 14+` saja, sementara paket di `Packages/` menargetkan `macOS 14+` **dan** `iOS 17+`. Seluruh 237 uji dijalankan dan lulus di kedua platform, ditambah 2 uji sesi audio yang khusus iOS:

```bash
cd Packages/LibraryKit
xcodebuild test -scheme LibraryKit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Batas ini disengaja: lapisan `Packages/` tidak boleh mengimpor AppKit maupun UIKit sama sekali, dan yang khusus platform dipagari `#if os(macOS)` atau `#if os(iOS)` — sejauh ini `FolderWatcher` (FSEvents macOS-only) dan `AudioSessionCoordinator` di PlayerKit (`AVAudioSession` wajib di iOS supaya audio jalan saat layar terkunci). Batas ini yang membuat `iOSApp/` bisa ada sama sekali: seluruh `Packages/` dipakai apa adanya, tanpa satu baris pun diubah.

**`iOSApp/` berstatus percobaan, bukan target yang dipelihara paralel dengan macOS.** Dibangun untuk membuktikan seluruh `Packages/` benar-benar portabel dan aplikasinya bisa berjalan sungguhan di iOS Simulator — sudah terbukti: pemindaian, pembacaan tag FLAC, ekstraksi sampul, dan pemutaran semuanya jalan dengan data nyata. Tapi `AppEnvironment` dan sebagian besar ViewModel di `iOSApp/Sources/OffMusicMobile/` adalah **salinan** dari `OffMusic/App/` dan `OffMusic/ViewModels/` versi macOS — bukan lewat paket bersama. Ini disengaja (lihat komentar `ponytail:` di `iOSApp/Package.swift`) supaya struktur impor aplikasi macOS yang sudah jalan tidak ikut berubah demi mengurangi duplikasi beberapa ratus baris kode glue. Kalau iOS jadi target yang benar-benar dipelihara, upgrade ke paket `AppCore` bersama dulu sebelum menambah fitur — jangan menduplikasi ViewModel baru ke `iOSApp/` tanpa mempertimbangkan itu.

Di simulator, aplikasi iOS tidak butuh `.xcodeproj` — `iOSApp/Package.swift` dibangun langsung lewat `xcodebuild -scheme OffMusicMobile -destination 'platform=iOS Simulator,...'` tanpa proyek Xcode sama sekali (diverifikasi bisa dilakukan sebelum kode ditulis). `iOSApp/Scripts/run-simulator.sh` merakit hasilnya jadi `.app`, menandatanganinya ad-hoc, lalu memasang dan menjalankannya — pola yang sama dengan `Scripts/bundle-app.sh` macOS, dengan tambahan langkah penandatanganan yang iOS wajibkan bahkan untuk simulator.

**iPhone fisik memakai `iOSApp/Device/OffMusicDevice.xcodeproj`, skema `OffMusic`.** `Package.swift` hanya menghasilkan binari mentah tanpa `.app`, dan paket SwiftPM tidak punya tempat untuk pengaturan signing, jadi perangkat fisik butuh target aplikasi sungguhan. Project ini sengaja setipis mungkin: satu target yang memakai ulang `OffMusicMobileApp.swift` dan menautkan produk `OffMusicMobileUI`. Letaknya di subfolder supaya `xcodebuild` di `iOSApp/` tetap memakai `Package.swift`. `Device/Info.plist` adalah salinan plist di `run-simulator.sh`, jadi ubah keduanya bersamaan. Akunnya Personal Team (gratis), jadi aplikasi di HP berhenti bisa dibuka 7 hari setelah dipasang sampai dijalankan ulang dari Xcode.

**Simulator tidak membuktikan perilaku iPhone.** Tiga hal ini baru ketahuan saat dijalankan di perangkat fisik: `setCategory(.playback, options: [.allowBluetoothA2DP, .allowAirPlay])` ditolak iPhone dengan OSStatus -50 (opsi itu hanya sah untuk `.playAndRecord`); closure yang diserahkan ke MediaPlayer, seperti `MPMediaItemArtwork` dan handler `MPRemoteCommand`, wajib `@Sendable` karena dipanggil dari antrean lain, kalau tidak mewarisi isolasi main actor dan menghentikan aplikasi saat runtime; dan wadah data berganti UUID setiap aplikasi dipasang ulang. Fitur yang menyentuh audio, Now Playing, atau path berkas perlu dicoba di iPhone sebelum dinyatakan selesai.

**Aturan ketergantungan** — searah, tidak boleh ada siklus:

```
App  →  PlayerKit, DownloadKit, ArchiveKit, LibraryKit
DownloadKit  →  LibraryKit, ArchiveKit
PlayerKit    →  LibraryKit
ArchiveKit   →  (tidak bergantung apa pun)
LibraryKit   →  (hanya GRDB)
```

`ArchiveKit` sengaja tidak tahu apa-apa tentang database. Ia mengembalikan model domain murni (`RemoteTrack`), dan `DownloadKit` yang memetakannya ke baris tabel. Ini yang membuat penambahan sumber baru (Jamendo, FMA) nanti cuma perlu satu file implementasi `MusicSource`.

---

## Perintah

```bash
# Build & uji satu paket
swift build --package-path Packages/ArchiveKit
swift test  --package-path Packages/ArchiveKit

# Uji satu berkas saja saat iterasi cepat
swift test --package-path Packages/ArchiveKit --filter AudioFileSelectorTests

# Terapkan skema ke database baru
sqlite3 ~/Library/Application\ Support/OffMusic/library.db < schema.sql

# Inspeksi database saat debugging
sqlite3 ~/Library/Application\ Support/OffMusic/library.db
```

**Aplikasi dibangun lewat SwiftPM, bukan target aplikasi Xcode.** `swift build` menghasilkan binari; `Scripts/bundle-app.sh` membungkusnya jadi `.app` lengkap dengan `Info.plist`. Tanpa `Info.plist`, macOS memperlakukannya sebagai proses baris perintah — tanpa menu bar, tanpa ikon Dock.

```bash
swift build && ./Scripts/bundle-app.sh debug && open .build/debug/OffMusic.app
```

**Periksa tampilan lewat mode potret**, jangan hanya membaca kode:

```bash
swift run OffMusic --snapshot /tmp/potret
```

Mode ini merender layar ke PNG tanpa membuka jendela dan tanpa izin perekaman layar. `ImageRenderer` tidak bisa merender isi `ScrollView` maupun wadah `Lazy…`, jadi `Snapshot.swift` menyusun ulang isinya dengan tumpukan biasa memakai komponen yang sama — yang diverifikasi komponen dan temanya, bukan perilaku menggulirnya.

**Uji memakai swift-testing** (`import Testing`, `@Test`, `#expect`), bukan XCTest. Butuh Xcode terpasang — XCTest maupun swift-testing ikut Xcode, tidak ada di Command Line Tools.

Uji yang menyentuh jaringan **mati secara default**. SwiftPM belum punya opsi penyaringan berdasarkan tag, jadi gerbangnya variabel lingkungan:

```bash
OFFMUSIC_UJI_JARINGAN=1 swift test --package-path Packages/ArchiveKit
```

Sebelum menyatakan pekerjaan selesai, jalankan build dan test. Jangan lapor "selesai" berdasarkan pembacaan kode saja.

---

## Aturan database yang tidak boleh dilanggar

Skema lengkap ada di `schema.sql`. Yang paling sering salah:

**`tracks.file_path` boleh NULL.** NULL berarti track sudah dikenal tapi audionya belum ada di disk — hasil pencarian Internet Archive yang disimpan. Kolom turunan `is_offline` di view `v_tracks` yang membedakan. **Jangan pernah asumsikan `file_path` selalu terisi.** Setiap tempat yang memutar audio wajib memeriksa ini dulu.

**Query lewat view `v_tracks` dan `v_albums`, bukan tabel mentah.** View sudah menggabungkan artist dan album serta menghitung `is_offline`. UI tidak boleh peduli asal track.

**Album dikelompokkan lewat `sort_title + artist_id`, bukan judul saja.** Kalau dikelompokkan hanya lewat judul, semua album bernama "Greatest Hits" dari artis berbeda akan menyatu, dan setiap kompilasi "Various Artists" akan pecah berantakan. Gunakan **album artist**, bukan track artist.

**`playlist_tracks.position` bertipe REAL.** Menyisipkan track antara posisi 1.0 dan 2.0 cukup memakai 1.5 — jangan menulis ulang seluruh baris saat drag-and-drop. Lakukan renumber hanya kalau selisih antar-posisi turun di bawah 0.0001.

**Tabel `downloads` menyimpan URL dan nama file sendiri**, bukan hanya foreign key ke `tracks`. Ini disengaja: kalau pengguna menghapus track saat unduhan sedang berjalan, antriannya tidak ikut rusak.

**`tracks_fts.rowid` selalu sama dengan `tracks.id`.** Tidak ada tabel jembatan — cukup `JOIN v_tracks v ON v.id = f.rowid`. Tabelnya contentless, jadi isinya **wajib diperbarui manual** setiap kali track disisipkan atau judul/artis/albumnya berubah: `DELETE` dulu berdasarkan rowid, lalu `INSERT`. Yang otomatis hanya penghapusan, lewat trigger `BEFORE DELETE`. Jangan menghapus `contentless_delete = 1` dari definisi tabel — tanpa itu SQLite menolak `DELETE` dan setiap penghapusan track akan gagal.

**Folder perpustakaan diakses lewat bookmark, bukan lewat path.** `library_folders.bookmark` menyimpan bookmark security-scoped; path hanya teks, dan tidak membawa izin apa pun. Di aplikasi yang disandbox — syarat Mac App Store, dan wajib di iOS — akses dari panel pemilih berkas hilang begitu aplikasi berhenti, jadi tanpa bookmark folder musik pengguna jadi tidak terbaca setelah dijalankan ulang. Pakai `FolderStore.add(url:)` yang membuat bookmark selagi aksesnya masih terbuka, jangan `add(path:)`. Setiap pembacaan berkas di dalamnya dibungkus `SecurityScopedFolder.withAccess`.

**Path tersimpan absolut, sementara wadah aplikasi iOS tidak tetap.** UUID di path berganti setiap aplikasi dipasang ulang. `LibraryDatabase.relocateContainer` menyesuaikannya saat aplikasi mulai, sebelum pemindaian pertama. Kolom baru yang menyimpan path ke dalam wadah wajib ditambahkan ke `containerPathColumns`.

**Semua perubahan skema lewat migrasi GRDB.** Jangan mengedit `schema.sql` untuk database yang sudah terisi. Tambahkan migrasi baru di `LibraryKit/Database/Migrations.swift` dan perbarui `schema.sql` agar tetap cocok untuk instalasi baru.

---

## Konvensi kode

**Concurrency.** Swift 6 strict mode. Model domain harus `Sendable`. Akses database lewat `DatabaseQueue`/`DatabasePool` milik GRDB, jangan bikin lock sendiri. Operasi `AVAudioEngine` dijalankan di antrian serial khususnya sendiri.

**Penanganan error.** Setiap modul punya enum error dengan `LocalizedError`, pesan dalam bahasa Indonesia karena tampil langsung ke pengguna. Jangan `try!` atau `fatalError()` di jalur yang menyentuh input pengguna atau jaringan — file audio rusak dan respons API aneh itu normal, bukan kasus luar biasa.

**View tetap tipis.** Tanpa query database, tanpa panggilan jaringan, tanpa parsing di dalam `body`. Semua lewat ViewModel `@Observable`.

**Daftar panjang wajib virtualized.** `LazyVStack` atau `List`. Perpustakaan 50.000 track harus tetap mulus.

**Artwork disimpan sebagai path file, bukan BLOB.** Kolom `albums.artwork_path` menunjuk ke berkas cache. Menyimpan gambar di SQLite membengkakkan database dan memperlambat query.

**Penulisan file selalu lewat `.partial`.** Tulis ke `nama.partial`, baru `rename` setelah selesai. Kalau tidak, scanner akan mengindeks file setengah jadi sebagai track rusak.

---

## Jebakan yang sudah pernah menggigit

Ini bukan daftar teoretis — semuanya berasal dari respons archive.org yang nyata, terekam di `api-shapes.md`. Semuanya sudah ditangani di `ArchiveKit` dan punya uji regresinya masing-masing; daftar ini ada supaya tidak ada yang "menyederhanakan" penanganannya kembali.

**Metadata track hanya ada di file `original` milik Internet Archive.** File derivative (`.mp3` hasil transkode dari `.flac`) hanya punya `name`, `format`, `size`. Memilih derivative tanpa menyalin metadata dari original-nya membuat nomor track hilang dan urutan album jadi acak. Tanganinya di `AudioFileSelector.merge()`, dan tulis fungsi itu **bersamaan** dengan logika pemilihan varian — bukan menyusul. Uji regresinya kasus 3 di `test-cases.md`.

**Tipe JSON dari Internet Archive tidak konsisten.** `creator`, `collection`, `subject` bisa String atau array String pada item berbeda. `size` dan `length` dikirim sebagai String. Semua field longgar dibungkus `IAValue` — pakai itu, jangan `String` atau `Int` langsung.

**`length` punya dua format.** `"351.4"` (detik desimal) dan `"5:51"` / `"1:02:33"` (jam:menit:detik). Selalu lewat `IAValue.durationMS`.

**Item Internet Archive yang tidak ada mengembalikan `{}` dengan status 200**, bukan 404. Periksa `IAMetadataEnvelope.isEmpty`.

**Format tag berbeda per codec.** MP3 pakai ID3v2, FLAC pakai Vorbis comments, M4A pakai atom MP4. `MetadataReader` memetakan ketiganya lewat nama kunci mentah, karena `AVAsset` mengembalikan `TIT2` untuk MP3 dan `TITLE` untuk FLAC — bukan kunci umum yang seragam.

> **Catatan: TagLib dihapus dari rencana.** Dokumen ini sebelumnya menyebut `AVAsset` lemah untuk FLAC dan mensyaratkan bridge C++ ke TagLib. Itu sudah tidak berlaku di macOS 26: `AVAsset` mengekspos `AVMetadataFormat.org.xiph.vorbis-comment` dan mengembalikan seluruh tag FLAC, termasuk `ALBUMARTIST`, `TRACKNUMBER`, dan `DISCNUMBER`. Diverifikasi langsung dengan berkas FLAC ber-Vorbis-comment dan MP3 ber-ID3v2 nyata dari archive.org. Dengan begitu proyek ini tidak punya dependensi non-Swift sama sekali. Kalau nanti ada format yang benar-benar tidak tertangani, barulah TagLib dipertimbangkan lagi — jangan ditambahkan tanpa berkas yang membuktikan perlunya.

**Artwork bisa tertanam di file atau berupa `cover.jpg` di folder.** Periksa keduanya, cache hasilnya ke disk, jangan ekstrak ulang setiap render.

---

## Lisensi dan atribusi

Sebagian besar audio di Internet Archive berlisensi Creative Commons, dan **lisensi CC-BY mewajibkan atribusi.** Ini bukan formalitas hukum yang bisa ditunda ke nanti.

- Kolom `tracks.license` dan `tracks.attribution` wajib terisi untuk setiap track hasil unduhan.
- Halaman detail track wajib menampilkan kredit artis dan tautan ke sumber.
- Item tanpa `licenseurl` diperlakukan sebagai `unknown` dengan `requiresAttribution = true` — default konservatif, sengaja.
- Koleksi `etree` (rekaman konser live) punya ketentuan izin taper sendiri, bukan CC. Jangan asumsikan boleh redistribusi.

Kalau ada fitur baru yang menyentuh track hasil unduhan, pastikan atribusinya ikut terbawa.

---

## Peta jalan

Urutan ini disengaja — setiap tahap bergantung pada yang sebelumnya.

Rincian per fase, termasuk estimasi dan risiko, ada di `RENCANA.md`.

- [x] Skema database (`schema.sql`) — terverifikasi terpasang bersih di SQLite 3.51
- [x] Fondasi: git, `.gitignore`, kerangka SwiftPM
- [x] `ArchiveKit`: model, decoder toleran, pemilihan file + `merge()`
- [x] `InternetArchiveSource` — perekat pencarian + metadata
- [x] Lapisan database GRDB + migrasi
- [x] Scanner perpustakaan lokal (walk folder, parse tag, indeks inkremental)
- [x] Audio engine (putar/jeda/seek/antrian, lalu gapless)
- [x] UI perpustakaan (grid album, daftar track, mini player)
- [x] Manajer unduhan (antrian, resume, retry backoff)
- [x] Layar penemuan Internet Archive + panel antrian unduhan
- [x] Pencarian via FTS5
- [x] Playlist
- [x] Pemantau folder (FSEvents) + pintasan papan ketik
- [ ] ReplayGain — analisis kenyaringan, belum dikerjakan

---

## Cara bekerja di proyek ini

Baca `schema.sql` sebelum menyentuh apa pun yang berhubungan dengan data — struktur tabel adalah kontrak antar-modul.

Kalau sebuah keputusan bertentangan dengan yang tertulis di sini, bilang dan jelaskan alasannya. Jangan diam-diam mengambil arah berbeda. Dokumen ini bisa salah atau usang — tapi perubahannya harus disadari, bukan tidak sengaja.

Kalau ragu antara dua pendekatan dan keduanya masuk akal, tanya. Kalau salah satunya jelas lebih baik, kerjakan dan jelaskan kenapa.
