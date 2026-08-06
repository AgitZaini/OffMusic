# Rencana pengembangan

Disusun dari isi folder ini per 2026-08-05: `CLAUDE.md`, `schema.sql`, `SKILL.md`,
`api-shapes.md`, `test-cases.md`, dan bundel `internet-archive-audio.skill`.

---

## 1. Kondisi nyata saat ini

Folder ini berisi **enam berkas dokumen dan nol baris kode**. Tidak ada `Resonate/`,
tidak ada `Packages/`, tidak ada `Tests/` — seluruh struktur folder di `CLAUDE.md`
masih berupa rencana, bukan deskripsi.

Ini penting karena `CLAUDE.md` menuliskannya seolah sudah jadi:

| Yang tertulis di `CLAUDE.md` | Kenyataan |
|---|---|
| Peta jalan: `[x] Klien Internet Archive: model, decoder, pemilihan file` | belum ada |
| `ArchiveKit/ # klien Internet Archive (sudah ada)` | belum ada |
| `MusicSource.swift`, `ArchiveWire.swift`, `AudioFileSelector.swift`, `InternetArchiveSource.swift` | belum ada |
| "Sudah ditangani di `AudioFileSelector.merge()` — jangan hapus fungsi itu" | fungsi itu belum pernah ditulis |
| "semuanya sudah ditemukan saat membangun `ArchiveKit`" (bagian Jebakan) | tidak ada `ArchiveKit` untuk dibangun |

Dua kemungkinan: kodenya hilang/belum pernah di-commit, atau dokumen ini memang
ditulis sebagai **spesifikasi di muka** dan penandaan `[x]` itu keliru.

Bedanya besar untuk rencana ini. Kalau kodenya pernah ada, langkah pertama adalah
mencarinya; kalau tidak, ArchiveKit harus ditulis dari nol. Rencana di bawah
mengasumsikan **ditulis dari nol** — asumsi paling aman, dan tetap benar walaupun
nanti kode lama ketemu (jadi bahan banding, bukan pekerjaan terbuang).

Kabar baiknya: dokumen yang ada itu **spesifikasi yang tidak biasa lengkapnya**.
`api-shapes.md` sudah memuat contoh respons nyata, dan `test-cases.md` sudah memuat
10 kasus uji lengkap dengan nilai harapan. Untuk ArchiveKit, ini praktis berarti
test-nya sudah ditulis duluan sebelum kodenya ada.

### Yang sudah diverifikasi di mesin ini

| Hal | Status |
|---|---|
| Swift 6.3.3, target arm64-apple-macosx26 | ada |
| macOS 26.5.2 (target proyek `macOS 14+`) | ada |
| SQLite 3.51.0 — FTS5 + STRICT tables | ada |
| `schema.sql` diterapkan ke database kosong | **bersih, tanpa error** |
| GRDB 7.11.1 resolve & build | ada |
| SQLite yang di-link GRDB | 3.51.0 — sama dengan CLI, `contentless_delete` tersedia |
| Xcode 26.6 + swift-testing 1902 | ada — `swift test` jalan |
| **git** | ~~bukan repositori~~ — sudah `git init` di Fase 0 |

---

## 2. Empat hal yang memblokir, dan harus dibereskan lebih dulu

### 2.1 Nama aplikasi belum diputuskan

`CLAUDE.md` masih memuat baris yang seharusnya dihapus:

> Ganti `Resonate` dengan nama aplikasi yang kamu pilih, lalu hapus baris ini.

Tapi seluruh dokumen tetap memakai `Resonate`, sementara foldernya bernama
`OffMusic`. Ini bukan soal kosmetik — namanya melekat pada bundle identifier,
nama scheme, nama modul, dan path `~/Library/Application Support/<Nama>/library.db`.
Mengubahnya setelah ada database berisi data berarti memindahkan data pengguna.

**Putuskan sebelum `swift package init` pertama.**

> **Sudah diputuskan: `OffMusic`.** Seluruh `CLAUDE.md` sudah disesuaikan dan
> baris instruksi "ganti Resonate..." dihapus.

### 2.2 Belum ada git

Belum ada satu pun commit. Sebelum menulis kode: `git init`, plus `.gitignore`
untuk `.build/`, `DerivedData/`, `*.xcuserdatad`, dan `.DS_Store` (yang sudah
telanjur ada di folder ini).

> **Selesai di Fase 0.**

### 2.3 Xcode belum terpasang — *sudah beres, dicatat sebagai riwayat*

Saat rencana ini disusun, `xcode-select` masih menunjuk ke
`/Library/Developer/CommandLineTools`, sehingga `xcodebuild` tidak bisa
dijalankan sama sekali.

Dampaknya lebih luas dari yang terlihat, dan baru ketahuan saat Fase 0
dikerjakan: **tidak ada framework test sama sekali di Command Line Tools.**
Bukan hanya XCTest — swift-testing juga ikut Xcode, bukan toolchain Swift.

```
error: no such module 'XCTest'
error: no such module 'Testing'
```

Yang ada di CLT hanya `XCTestSupport.framework` (private), bukan XCTest yang
bisa di-link. Jadi `swift test` **tidak bisa dipakai di mesin ini** sampai Xcode
terpasang. `swift build` sendiri baik-baik saja.

Ini sempat menggeser Xcode dari kebutuhan Fase 5 menjadi kebutuhan Fase 1 —
Fase 1 justru fase yang paling bergantung pada uji otomatis, karena 10 kasus
ujinya sudah ditulis lebih dulu di `test-cases.md`.

> **Terselesaikan.** Xcode 26.6 terpasang, `xcode-select` menunjuk ke
> `/Applications/Xcode.app/Contents/Developer`. XCTest dan swift-testing
> (versi 1902) keduanya tersedia.
>
> Harness sementara `<Nama>Checks` yang dipakai di Fase 0 sudah dibongkar dan
> isinya dipindahkan ke `Tests/` sebagai swift-testing. Proyek ini memakai
> **swift-testing**, bukan XCTest: `@Test`, `#expect`, `@Suite`.
>
> Uji yang menyentuh jaringan ditandai `.tags(.jaringan)` **dan** digerbangi
> `.enabled(if:)` lewat variabel lingkungan, karena SwiftPM ternyata tidak
> menyediakan penyaringan berdasarkan tag di baris perintah — `--skip-tag` tidak
> ada. Nyalakan dengan `OFFMUSIC_UJI_JARINGAN=1 swift test`.

### 2.4 `schema.sql` punya dua cacat — perbaiki mumpung belum ada data

Skemanya diterapkan bersih, tapi dua bagian tidak berperilaku seperti yang
diniatkan. Keduanya saya uji langsung, bukan dibaca dari kode.

#### Cacat A — penghapusan baris FTS tidak pernah terjadi (dua sebab bertumpuk)

`CLAUDE.md` mengandalkan trigger ini untuk menjaga indeks pencarian tetap bersih:

```sql
CREATE TRIGGER trg_tracks_fts_delete
AFTER DELETE ON tracks
BEGIN
    DELETE FROM tracks_fts
    WHERE rowid = (SELECT rowid FROM tracks_fts_map WHERE track_id = OLD.id);
END;
```

Uji nyata — sisipkan 1 track + 1 baris FTS + 1 baris map, lalu hapus track-nya:

```
fts rows sebelum delete: 1
fts rows sesudah delete: 1     <-- seharusnya 0
map rows sesudah delete: 0
```

Ada **dua** kesalahan yang kebetulan saling menutupi:

1. **Urutan cascade.** `tracks_fts_map.track_id` punya `ON DELETE CASCADE`, dan
   SQLite menjalankan cascade itu **sebelum** trigger `AFTER DELETE ON tracks`
   berjalan. Jadi saat trigger mencari `rowid`, baris map-nya sudah lenyap dan
   subquery mengembalikan `NULL`. `DELETE ... WHERE rowid = NULL` tidak cocok
   dengan apa pun.

2. **Tabel FTS contentless menolak `DELETE`.** Kalau kesalahan pertama diperbaiki
   dan subquery mulai mengembalikan rowid asli, yang muncul justru error keras:

   ```
   Runtime error: cannot DELETE from contentless fts5 table: tracks_fts
   ```

   `content = ''` tanpa `contentless_delete = 1` memang tidak mengizinkan
   penghapusan. Opsi itu tersedia sejak SQLite 3.43 dan sudah terverifikasi
   bekerja di 3.51 pada mesin ini.

Gejalanya di aplikasi: setiap track yang dihapus **tetap muncul di hasil
pencarian selamanya**, menunjuk ke `track_id` yang sudah tidak ada. Dan begitu
sebab pertama diperbaiki tanpa sebab kedua, penghapusan track akan gagal total.

**Perbaikan yang diusulkan — sekalian menyederhanakan:** buang `tracks_fts_map`.
Tabel jembatan itu tidak dibutuhkan; `tracks.id` bisa langsung dipakai sebagai
`tracks_fts.rowid` karena keduanya sama-sama `INTEGER PRIMARY KEY`.

```sql
CREATE VIRTUAL TABLE tracks_fts USING fts5(
    title, artist_name, album_title,
    content = '',
    contentless_delete = 1,          -- WAJIB agar DELETE legal
    tokenize = "unicode61 remove_diacritics 2"
);

-- BEFORE, bukan AFTER: jalan sebelum cascade apa pun menyentuh baris lain
CREATE TRIGGER trg_tracks_fts_delete
BEFORE DELETE ON tracks
FOR EACH ROW
BEGIN
    DELETE FROM tracks_fts WHERE rowid = OLD.id;
END;
```

Ini menghapus satu tabel, satu index, dan satu JOIN dari setiap query pencarian.
Contoh query di bagian bawah `schema.sql` ikut menyusut:

```sql
SELECT v.* FROM tracks_fts f
JOIN v_tracks v ON v.id = f.rowid      -- tanpa tracks_fts_map
WHERE tracks_fts MATCH 'beat*'
ORDER BY rank LIMIT 50;
```

#### Cacat B — `trg_tracks_updated` adalah ranjau rekursi

```sql
CREATE TRIGGER trg_tracks_updated
AFTER UPDATE ON tracks
BEGIN
    UPDATE tracks SET updated_at = unixepoch() WHERE id = NEW.id;
END;
```

Trigger `UPDATE ON tracks` yang isinya `UPDATE tracks`. Aman **hanya** selama
`PRAGMA recursive_triggers` mati — dan itu memang default SQLite. Dinyalakan:

```
Runtime error: too many levels of trigger recursion
```

Selama tidak ada yang menyalakan pragma itu, ini tidak meledak. Tapi ia
bergantung pada sebuah default global yang tidak terlihat dari kode Swift mana
pun, dan siapa pun yang menyalakannya nanti akan melihat setiap penulisan ke
`tracks` gagal tanpa sebab yang jelas.

Masalah kedua yang lebih sering menggigit: trigger ini **menimpa `updated_at`
tanpa syarat**. Kode yang sengaja menetapkan `updated_at` sendiri — misalnya
scanner yang menyalin mtime berkas — akan dibatalkan diam-diam.

**Perbaikan:** beri penjaga agar tidak jalan saat `updated_at` sudah diurus
pemanggilnya. Ini sekaligus memutus rekursi, karena UPDATE dari dalam trigger
tidak lagi memenuhi syarat `WHEN`.

```sql
CREATE TRIGGER trg_tracks_updated
AFTER UPDATE ON tracks
FOR EACH ROW
WHEN NEW.updated_at = OLD.updated_at
BEGIN
    UPDATE tracks SET updated_at = unixepoch() WHERE id = NEW.id;
END;
```

#### Yang sudah benar dan sengaja tidak diubah

`idx_albums_identity` memakai `COALESCE(artist_id, -1)`, sehingga dua album
`"Greatest Hits"` yang sama-sama tanpa artist akan bertabrakan dan menyatu.
Sudah diuji dan memang berperilaku begitu. Ini konsekuensi wajar dari aturan
"kelompokkan lewat `sort_title + artist_id`" di `CLAUDE.md` — track tanpa album
artist memang tidak punya dasar untuk dipisahkan. Dibiarkan apa adanya.

> Karena belum ada database terpasang, semua ini masuk langsung ke `schema.sql`.
> Aturan "semua perubahan skema lewat migrasi" di `CLAUDE.md` mulai berlaku
> setelah `Migrations.swift` ada di Fase 2 — bukan sekarang.

---

## 3. Urutan pengerjaan

Mengikuti peta jalan `CLAUDE.md` — urutannya memang sudah benar dan menghormati
aturan ketergantungan searah. Yang saya tambahkan hanya Fase 0 dan penempatan
kebutuhan Xcode.

Estimasi bersifat kasar dan mengasumsikan kerja terfokus, bukan kalender.

### Fase 0 — Fondasi · ~½ hari · tanpa Xcode

1. Putuskan nama aplikasi; rapikan `CLAUDE.md` (hapus baris instruksi, perbaiki
   penanda `[x]` yang keliru di peta jalan).
2. `git init` + `.gitignore`; commit seluruh dokumen yang ada sebagai titik nol.
3. Terapkan perbaikan skema dari bagian 2.4.
4. Mulai unduh Xcode di latar belakang.
5. Buat kerangka SwiftPM:

```
Packages/ArchiveKit  LibraryKit  PlayerKit  DownloadKit
```

Setiap paket: `Package.swift` dengan `swift-tools-version: 6.0`,
`platforms: [.macOS(.v14)]`, dan `swiftLanguageMode(.v6)` (strict concurrency).
Ketergantungan antar-paket dikunci di `Package.swift` sesuai aturan searah di
`CLAUDE.md` — `ArchiveKit` tanpa dependensi sama sekali.

6. Harness `<Nama>Checks` di tiap paket, sebagai pengganti sementara `swift test`
   (lihat 2.3).

**Selesai bila:** `swift build` hijau di keempat paket, dan pemeriksaan skema
lulus lewat SQLite yang dipakai GRDB — bukan cuma lewat CLI `sqlite3`.

> **Status: selesai.** `swift test` → 7 lulus, 0 gagal, termasuk
> regresi untuk cacat A dan B. GRDB 7.11.1, SQLite 3.51.0.

### Fase 1 — ArchiveKit · ~2–3 hari

Paling masuk akal didahulukan: tidak bergantung apa pun (`ArchiveKit → (tidak
bergantung apa pun)`), dan spesifikasi + kasus ujinya **sudah lengkap** di
`SKILL.md`, `api-shapes.md`, `test-cases.md`.

Urutan dalam paket, mengikuti arah ketergantungan antar-berkas:

| Berkas | Isi | Uji dari `test-cases.md` |
|---|---|---|
| `MusicSource.swift` | protokol `MusicSource`, `RemoteTrack`, `MusicSourceError`, `QualityPreference` — semua `Sendable` | — |
| `ArchiveWire.swift` | `IAValue` toleran (String/array/Int/Double/null), `durationMS` dua format, parser `track`, pemetaan lisensi | 4, 5, 6, 7 |
| `AudioFileSelector.swift` | saring → kelompokkan → pilih, plus **`merge()`** | 1, 2, **3**, 9, 10 |
| `InternetArchiveSource.swift` | `advancedsearch.php` + `/metadata`, `URLSession`, User-Agent, deteksi `{}`-200 | 8 |

Yang tidak boleh terlewat:

- **Kasus 3 adalah uji regresi**, dan hari ini ia menguji fungsi yang belum ada.
  `merge()` harus ditulis bersamaan dengan pemilihan varian, bukan menyusul —
  bug-nya justru tak terlihat kalau ditunda.
- Simpan respons di `api-shapes.md` sebagai fixture JSON di `Tests/`. Seluruh
  Fase 1 harus bisa diuji **tanpa menyentuh jaringan**.
- Tambah satu uji integrasi terpisah yang benar-benar memanggil archive.org,
  ditandai agar bisa dilewati di CI.
- `ArchiveKit` tidak boleh mengimpor GRDB atau `LibraryKit`. Sengaja.

**Selesai bila:** `swift test --package-path Packages/ArchiveKit` hijau untuk ke-10
kasus uji, tanpa jaringan.

> **Status: selesai.** 43 uji lulus — 39 tanpa jaringan, 4 sapuan lintas-koleksi
> yang digerbangi `OFFMUSIC_UJI_JARINGAN=1`.
>
> Dua temuan di luar dokumen:
>
> 1. **`mediatype:audio` saja menyembunyikan seluruh koleksi `etree`.** Item
>    rekaman konser bermediatype `etree`, bukan `audio` — sekitar 300.000 item
>    tidak pernah muncul. Contoh query ketiga di `api-shapes.md` juga terkena dan
>    sudah dikoreksi. `InternetArchiveSource` sekarang selalu memakai
>    `(mediatype:audio OR mediatype:etree)`.
>
> 2. **Kasus 10 di `test-cases.md` ambigu.** "Track tanpa nomor ditempatkan di
>    akhir" ternyata berarti akhir seluruh daftar, bukan akhir disc-nya sendiri.
>    Mengurutkan disc lebih dulu membuat track tanpa nomor menyelip di antara
>    disc 1 dan disc 2, jadi pemeriksaan `trackNo == nil` dijadikan kunci pertama.
>
> Berkas `License.swift` ditambahkan di luar empat berkas yang didaftar
> `CLAUDE.md` — pemetaan lisensi dan pembentukan teks atribusi cukup berdiri
> sendiri untuk tidak dititipkan ke `ArchiveWire.swift`.

### Fase 2 — LibraryKit / Database · ~2 hari

- GRDB sebagai satu-satunya dependensi.
- `Migrations.swift` — migrasi `v1` yang isinya persis `schema.sql` hasil Fase 0.
  Sejak titik ini, `schema.sql` dan `Migrations.swift` **wajib dijaga sinkron**.
- Model `Sendable`: `Track`, `Album`, `Artist`. Baca lewat `v_tracks`/`v_albums`,
  **tidak pernah** dari tabel mentah.
- `file_path` bertipe `String?` di seluruh lapisan. Jangan pernah paksa-buka.
  Turunkan `isOffline` dari view.
- Helper penyisipan playlist berbasis posisi `REAL` (sisip di 1.5), dengan
  renumber hanya saat selisih < 0.0001.
- `DatabaseQueue`/`DatabasePool` milik GRDB, tanpa lock buatan sendiri.

**Selesai bila:** uji round-trip untuk track lokal *dan* track `file_path IS NULL`;
uji bahwa menghapus track juga menghapus baris FTS-nya (regresi untuk cacat A).

> **Status: selesai.** 44 uji lulus.
>
> `Migrations.v1` dibangkitkan sekali dari `schema.sql` lalu **dibekukan** —
> migrasi yang sudah dirilis tidak boleh diedit. `MigrationTests` membandingkan
> skema hasil migrasi dengan skema hasil `schema.sql` objek per objek, jadi
> risiko "keduanya melenceng" yang tercatat di tabel bawah sudah tertangkap
> otomatis.
>
> PRAGMA (`journal_mode`, `foreign_keys`, `synchronous`) sengaja **tidak** ikut
> ke dalam migrasi: itu setelan koneksi, dan migrasi hanya jalan sekali seumur
> hidup database — koneksi berikutnya akan kehilangan setelannya. Tempatnya di
> `LibraryDatabase.makeConfiguration()`.
>
> `Track.playableURL()` melempar, bukan mengembalikan nil, supaya "belum
> diunduh" dan "berkasnya hilang" tidak bisa diperlakukan sama — keduanya butuh
> pesan berbeda ke pengguna.
>
> Uji renumber playlist diverifikasi lewat mutasi: dengan ambang dimatikan,
> celah anjlok ke 3.6e-12 dan ujinya gagal. Memeriksa tabrakan posisi saja tidak
> cukup — presisi `Double` masih sanggup di kedalaman itu.

### Fase 3 — LibraryKit / Scanner · ~3 hari

- Telusuri folder, filter ekstensi, hormati `library_folders`.
- Inkremental: bandingkan `file_mtime`, lewati yang tidak berubah.
- Baca tag: `AVAsset` untuk MP3/M4A, **TagLib untuk FLAC**.
- Cache artwork ke disk sebagai path, bukan BLOB; periksa tag tertanam *dan*
  `cover.jpg` di folder.
- Isi `tracks_fts` secara manual saat menyisipkan/memperbarui track.

> **Spike TagLib dulu, setengah hari, sebelum sisanya.** Bridge C++ lewat SwiftPM
> adalah bagian paling rewel di seluruh proyek dan satu-satunya dependensi non-Swift.
> Kalau ternyata menyulitkan, keputusannya diambil di sini — bukan setelah scanner
> selesai ditulis. Rencana cadangan: tunda FLAC, jalan dulu dengan `AVAsset` saja.

> **Status: selesai. 74 uji lulus.**
>
> **TagLib tidak jadi dipakai — dependensi non-Swift proyek ini nol.** Spike-nya
> menguji premisnya lebih dulu, bukan langsung membangun bridge: `AVAsset` di
> macOS 26 mengekspos `AVMetadataFormat.org.xiph.vorbis-comment` dan
> mengembalikan **seluruh** tag FLAC, termasuk `ALBUMARTIST`, `TRACKNUMBER`, dan
> `DISCNUMBER`. Diverifikasi dengan FLAC ber-Vorbis-comment buatan sendiri dan
> MP3 ber-ID3v2 nyata dari archive.org, keduanya kini jadi fixture permanen.
> Klaim "AVFoundation lemah untuk FLAC" di `CLAUDE.md` sudah usang dan sudah
> dikoreksi. Risiko terbesar di tabel bawah dengan begitu hilang, bukan
> ditangani.
>
> **Bug path yang ditemukan lewat uji:** `FileManager.enumerator` menghasilkan
> path yang sudah diresolusi (`/private/var/...`), sementara
> `resolvingSymlinksInPath()` justru **membuang** awalan `/private` dan
> menghasilkan `/var/...`. Keduanya "benar" menurut Foundation. Akibatnya
> pencocokan prefix tidak pernah cocok: pemindaian inkremental tidak mengenali
> satu pun berkas lama sehingga seluruh perpustakaan dibaca ulang setiap kali,
> dan tidak ada berkas hilang yang terdeteksi. Kena ke folder mana pun di bawah
> symlink — termasuk folder musik yang ditautkan ke drive eksternal.
> Perbaikannya: **kedua sisi** dilewatkan fungsi kanonikalisasi yang sama.
>
> Track hasil unduhan yang berkasnya hilang tidak dihapus barisnya — hanya
> `file_path`-nya dilupakan, supaya riwayat putar, status favorit, dan atribusi
> lisensinya tidak ikut hilang. Hanya `source = 'local'` yang benar-benar
> dihapus.

### Fase 4 — PlayerKit · ~3 hari

- `AVAudioEngine` + `AVAudioPlayerNode` di antrian serial khusus.
- Tahap 1: putar/jeda/seek/antrian. Tahap 2: gapless (jadwalkan buffer berikutnya
  sebelum yang sekarang habis).
- **Setiap jalur pemutaran wajib memeriksa `file_path != nil` lebih dulu** dan
  memberi error yang bisa dibaca pengguna, bukan crash.

> **Status: selesai. 52 uji lulus.**
>
> **Mesin audio diuji lewat render offline** (`enableManualRenderingMode`), jadi
> ujinya tidak butuh perangkat audio dan hasilnya deterministik. Yang diperiksa
> bukan "tidak ada error" tapi amplitudo audio yang benar-benar keluar —
> termasuk pemeriksaan bahwa **tidak ada kesunyian tepat di batas track**.
>
> Tiga temuan:
>
> 1. **`.dataPlayedBack` tidak pernah menyala di mode render manual.** "Played
>    back" merujuk pemutaran oleh perangkat sungguhan, dan di mode offline tidak
>    ada perangkat — jadi seluruh jalur maju-otomatis mustahil diuji dengannya.
>    Diganti `.dataRendered`, yang untuk keperluan ini justru lebih tepat:
>    callback-nya dipakai menggeser penunjuk antrian dan menjadwalkan track
>    berikutnya, sementara audio perpindahannya sudah diurus node.
>
> 2. **`playerTime(forNodeTime:)` menghentikan proses, bukan mengembalikan nil,**
>    kalau waktu node belum valid. Sebelum player pertama kali berjalan,
>    `lastRenderTime` mengembalikan objek bukan-nil yang belum valid — memanggil
>    tanpa penjagaan langsung membuat aplikasi mati.
>
> 3. **Gapless punya batas yang jujur: hanya berlaku antar-track dengan format
>    sama.** `AVAudioPlayerNode` menolak berkas yang formatnya tidak cocok dengan
>    sambungannya, dan mengganti sambungan wajib memutus node — pemutusan itu
>    sendiri yang menciptakan celah. Perpindahan 44,1 kHz ke 48 kHz karena itu
>    tetap berjeda, ditangani lewat jalur `play` biasa. `scheduleNext`
>    mengembalikan `false` alih-alih diam-diam mengklaim gapless. Ada ujinya.
>
> Antrian (`PlaybackQueue`) dipisah total dari mesin audio dan diuji sendiri —
> 22 uji untuk acak, ulangi, sisip, dan hapus, tanpa menyentuh audio sama sekali.

### Fase 5 — App shell + UI perpustakaan · ~4 hari

Titik pertama Xcode benar-benar wajib. Target aplikasi, DI container,
`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`, grid album, daftar track,
mini player. `LazyVStack`/`List` sejak awal — target 50.000 track. View tipis,
seluruh query lewat ViewModel `@Observable`.

> **Status: sebagian selesai.** Shell, tema, grid album, detail album, daftar
> lagu, pencarian, antrian, mini player, dan panel "sedang diputar" sudah jalan
> dan terverifikasi merender benar. `MPNowPlayingInfoCenter` /
> `MPRemoteCommandCenter` **belum** — dipindahkan ke Fase 7 bersama pintasan
> papan ketik, karena keduanya integrasi sistem, bukan UI.
>
> **Aplikasi dibangun sebagai executable SwiftPM, bukan target aplikasi Xcode.**
> `Scripts/bundle-app.sh` merakit `.app`-nya. Alasannya praktis: seluruh proyek
> tetap bisa dibangun dan diuji dari baris perintah, dan `.xcodeproj` yang
> ditulis tangan justru rapuh. Xcode tetap bisa membuka `Package.swift`
> langsung kalau perlu editor.
>
> **Tampilan diverifikasi lewat mode potret** (`--snapshot`), yang merender
> layar ke PNG memakai `ImageRenderer` tanpa membuka jendela. Ini menangkap tiga
> cacat nyata yang tidak terlihat dari membaca kode: `Slider` bawaan AppKit
> merender kuning mencolok dan mengabaikan warna aksen, judul panel meleset dari
> tengah karena ikut arus `HStack`, dan keadaan pemutaran tidak pernah sampai ke
> UI karena `PlayerViewModel.start()` belum dipanggil.
>
> Batas mode potret: `ImageRenderer` tidak merender isi `ScrollView` maupun
> wadah `Lazy…`. Wadah itu tetap dipakai di aplikasi sungguhan — 50.000 track
> wajib virtualized — jadi yang diverifikasi komponen dan temanya, bukan
> perilaku menggulirnya.
>
> Pemindaian otomatis saat aplikasi dibuka ditambahkan. Karena inkremental,
> biayanya kecil, dan gunanya menangkap berkas yang berubah selagi aplikasi
> tertutup.

### Fase 6 — DownloadKit · ~3 hari

Antrian dari tabel `downloads`; maksimal 2–3 unduhan bersamaan; tulis `.partial`
lalu `rename`; resume `Range` + `ETag`; backoff eksponensial dan hormati
`Retry-After`; verifikasi `md5` setelah selesai.

**Wajib:** setiap track hasil unduhan mengisi `license` dan `attribution`.
Ini persyaratan lisensi CC-BY, bukan penyempurnaan yang bisa ditunda.

> **Status: selesai. 38 uji lulus.**
>
> **Migrasi `v2` menambahkan kolom `downloads.expected_md5`** — perubahan skema
> pertama lewat jalur migrasi, dan uji kesetaraan dari Fase 2 langsung
> menangkap ketidakcocokannya. Ternyata perbandingannya terlalu ketat: teks
> `CREATE TABLE` yang tersimpan **selalu** berubah setelah
> `ALTER TABLE ADD COLUMN`, meski strukturnya identik. Ujinya sekarang
> membandingkan kolom lewat `PRAGMA table_info`, dan `schema.sql` menaruh kolom
> barunya paling akhir supaya urutan kolom instalasi baru sama dengan yang
> di-upgrade.
>
> **Bug nyata yang ditemukan lewat uji resume:** isi buffer yang belum sempat
> ditulis ke disk hilang saat sambungan putus — sampai 64 KB data yang sudah
> berhasil diunduh terbuang setiap kali terputus, dan unduhan yang putus sebelum
> buffer pertama penuh kehilangan **semuanya**, sehingga tidak ada titik untuk
> melanjutkan sama sekali. Diverifikasi lewat mutasi: dengan perbaikan itu
> dicabut, uji resume langsung gagal.
>
> Lisensi dan atribusi ditulis **saat pekerjaan masuk antrian**, bukan setelah
> unduhan selesai. Kalau ditunda, track yang unduhannya gagal tersimpan tanpa
> kredit — dan itu membuat pemakaian CC-BY tidak sah.
>
> **Belum ada UI-nya.** `DownloadKit` lengkap dan teruji, tapi belum ada layar
> untuk mencari di Internet Archive dan memasukkan track ke antrian, jadi
> fiturnya belum bisa dijangkau pengguna. Layar penemuan itu tidak terdaftar
> sebagai fase tersendiri di peta jalan — perlu diputuskan mau ditaruh di mana.

### Fase 7 — Pencarian FTS5, Playlist, Poles · ~4 hari

Pencarian lewat `tracks_fts` (query sudah menyusut berkat perbaikan cacat A),
playlist drag-and-drop, halaman detail track **dengan kredit artis dan tautan
sumber** (wajib untuk CC-BY), lalu ReplayGain, pemantau folder, pintasan papan ketik.

> **Status: sebagian selesai.**
>
> **Pencarian FTS5** sebenarnya sudah jadi sejak Fase 2 dan tersambung ke UI di
> Fase 5 — kolom pencarian di sidebar memakai `tracks_fts` dan masukan bebas
> pengguna disanitasi jadi query prefix berkutip.
>
> **Playlist** kini punya UI: daftar di kiri, isi di kanan, reorder lewat seret
> (`List.onMove`), dan menu konteks "Tambahkan ke playlist" di setiap baris lagu.
> `PlaylistStore` sendiri sudah lengkap dan teruji sejak Fase 2 — masalahnya sama
> dengan DownloadKit, yaitu belum ada pintunya.
>
> **Pemantau folder** memakai FSEvents, bukan polling: memindai ulang 50.000
> berkas setiap beberapa detik untuk berjaga-jaga akan membakar baterai tanpa
> alasan. Perubahan digabung dalam jendela dua detik — menyalin satu album
> menghasilkan puluhan kejadian, dan tiap kejadian memicu pemindaian sendiri
> berarti puluhan pemindaian yang saling menimpa. Ujinya memakai FSEvents
> sungguhan, termasuk satu yang membuktikan 12 perubahan beruntun menghasilkan
> paling banyak 3 laporan.
>
> **Pintasan papan ketik** sudah ada sejak Fase 5 lewat menu `Pemutaran` dan
> `Perpustakaan`.
>
> **ReplayGain belum dikerjakan.** Ini bukan poles melainkan pekerjaan
> tersendiri: menghitung kenyaringan butuh analisis EBU R128 atas seluruh berkas
> audio, dan skema sudah menyediakan `gain_track`, `gain_album`, dan `peak_track`
> untuk menampungnya. Perlu fase sendiri.
>
> **`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` juga belum** — dipindahkan
> ke sini dari Fase 5, dan masih tersisa. Keduanya butuh bundel ber-signature
> untuk berperilaku benar.

---

## 4. Risiko

| Risiko | Dampak | Penanganan |
|---|---|---|
| ~~Bridge TagLib C++ sulit di SwiftPM~~ | — | **Hilang.** `AVAsset` membaca Vorbis comments dengan baik di macOS 26; TagLib tidak dipakai sama sekali |
| Gapless tidak semulus harapan | alasan utama proyek ini native jadi goyah | Prototipe penjadwalan buffer lebih awal, di akhir Fase 4 |
| Xcode belum siap saat Fase 5 tiba | UI tertahan | Unduh sejak Fase 0; Fase 1–4 tidak terpengaruh |
| Metadata Internet Archive lebih berantakan dari contoh | data perpustakaan kotor | Decoder toleran + uji terhadap item nyata dari beberapa koleksi |
| `schema.sql` dan `Migrations.swift` melenceng | database baru ≠ database lama | Satu uji yang membandingkan hasil keduanya |

---

## 5. Yang perlu diputuskan sekarang

1. **Nama aplikasi** — `OffMusic`, `Resonate`, atau lainnya. Melekat pada bundle
   ID, nama modul, dan path database. Termurah diputuskan sekarang.
2. **ArchiveKit: pernah ada atau belum?** Kalau ada backup/commit lama di tempat
   lain, cari dulu sebelum Fase 1 — bisa memangkas 2–3 hari.
3. **Xcode** — mulai unduh sekarang, atau tunda dan kerjakan Fase 1–4 dulu.

Catatan kecil, tanpa urgensi: `SKILL.md`, `api-shapes.md`, dan `test-cases.md` di
root **identik** dengan isi bundel `internet-archive-audio.skill`. Duplikat.
Pertahankan bundelnya sebagai sumber kebenaran, atau salinan root-nya — bukan
keduanya, supaya tidak ada yang mengedit versi yang salah.
