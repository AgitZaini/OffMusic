---
name: internet-archive-audio
description: Cara mengambil, memilih, dan mengunduh file audio dari Internet Archive (archive.org) dengan benar — termasuk decoding JSON yang tipenya tidak konsisten, memilih satu file terbaik dari puluhan varian dalam satu item, memetakan lisensi Creative Commons, dan menyusun antrian unduhan yang bisa di-resume. Gunakan skill ini setiap kali pekerjaan menyentuh archive.org, endpoint advancedsearch atau /metadata, pencarian musik berlisensi terbuka, unduhan audio dari sumber web, atau penambahan sumber musik baru ke aplikasi — bahkan bila pengguna tidak menyebut "Internet Archive" secara eksplisit. Juga gunakan bila ada permintaan mengunduh audio dari SoundCloud, YouTube, atau Bandcamp, karena skill ini menjelaskan alternatif legal yang harus ditawarkan.
---

# Audio Internet Archive

Internet Archive adalah satu-satunya sumber unduhan di proyek ini. API-nya gratis dan tanpa autentikasi, tapi bentuk datanya jauh lebih berantakan daripada API musik biasa. Skill ini merangkum apa yang sudah terbukti bermasalah, supaya tidak ditemukan ulang.

## Endpoint

| Fungsi | URL |
|---|---|
| Pencarian | `https://archive.org/advancedsearch.php` |
| Metadata item + daftar file | `https://archive.org/metadata/{identifier}` |
| Unduh berkas | `https://archive.org/download/{identifier}/{filename}` |
| Paginasi dalam (opsional) | `https://archive.org/services/search/v1/scrape` |

Tanpa API key. Selalu kirim header `User-Agent` yang menyebut nama aplikasi dan kontak — Internet Archive adalah organisasi nirlaba dan meminta ini.

**Batas paginasi:** `advancedsearch.php` hanya melayani hasil terurut sampai baris ke-10.000. Untuk pencarian normal ini tidak pernah jadi masalah. Kalau perlu menelusuri koleksi lebih dalam, pindah ke endpoint `scrape` yang berbasis cursor.

Minta hanya field yang dipakai lewat parameter `fl[]` berulang. Respons default sangat besar.

```
advancedsearch.php?q=...&fl[]=identifier&fl[]=title&fl[]=creator&rows=40&page=1&output=json
```

## Bentuk data yang harus diantisipasi

Ini bagian tersulitnya. Decoder yang kaku akan crash pada item pertama yang formatnya berbeda.

**Tipe berubah-ubah antar item.** Field yang sama bisa datang sebagai String tunggal atau array String — bergantung pada bagaimana pengunggahnya mengisi metadata:

```json
"collection": ["78rpm", "audio_music"],
"creator": "Artur Rodzinski, conductor"
```

Bungkus setiap field longgar dalam tipe toleran (`IAValue` di `ArchiveKit`) yang menerima String, array, Int, Double, atau null dan menormalkan ke `[String]`. Jangan pernah men-decode langsung ke `String` atau `Int`.

**Angka dikirim sebagai string.** `"size": "8419768"`, `"length": "351.4"`. Parse, jangan asumsikan tipe numerik.

**`length` punya dua format berbeda.** Detik desimal (`"351.4"`) pada sebagian besar item, dan `jam:menit:detik` (`"5:51"`, `"1:02:33"`) pada koleksi `etree`. Tangani keduanya dalam satu parser.

**`track` bisa `"1"`, `"1/3"`, atau `"A1"`** (sisi piringan hitam). Ambil digit dari segmen sebelum garis miring.

**Item tidak ada mengembalikan `{}` dengan status 200**, bukan 404. Periksa apakah `metadata` dan `files` sama-sama kosong sebelum menyimpulkan sukses.

## Memilih file dari satu item

Satu item bisa berisi puluhan berkas: audio asli, beberapa derivative dengan bitrate berbeda, plus sampah. Contoh isi nyata satu item:

```
20150314070001.flac            <- asli
20150314070001.mp3             <- derivative
20150314070001.ogg             <- derivative
20150314070001_64kb.mp3        <- derivative bitrate rendah
20150314070001.png             <- buang
20150314070001_spectrogram.png <- buang
20150314070001.afpk            <- buang (fingerprint audio)
sample.mp3                     <- buang (pratinjau 30 detik)
__ia_thumb.jpg                 <- buang
WUVTFM_..._files.xml           <- buang
WUVTFM_..._archive.torrent     <- buang
```

Alurnya tiga langkah:

**1. Saring.** Buang berdasarkan ekstensi, nilai `format`, awalan `__`, dan nama berkas yang diawali `sample.`. Simpan hanya ekstensi audio yang dikenal.

**2. Kelompokkan varian per track logis.** Derivative menunjuk induknya lewat field `original`. Kalau field itu kosong, pakai nama berkas tanpa ekstensi sebagai kunci, dan buang sufiks bitrate seperti `_64kb`.

**3. Pilih satu varian per grup** sesuai preferensi kualitas — lossless, seimbang (lossy terbaik), atau terkecil. Dalam format yang sama, ukuran berkas lebih besar berarti bitrate lebih tinggi.

### Jebakan utama: metadata hanya ada di file `original`

Ini bug yang paling mudah lolos ke produksi.

Judul, nomor track, album, dan artis **hanya menempel pada berkas dengan `source: "original"`**. Berkas derivative hanya membawa `name`, `format`, `size`, dan `original`.

Jadi begitu langkah 3 memilih varian derivative — yang sering terjadi pada mode "seimbang", karena aslinya FLAC dan yang dipilih MP3 — seluruh metadatanya hilang. Gejalanya tidak langsung terlihat: aplikasi tetap jalan, unduhan tetap berhasil, tapi urutan album jadi acak dan judul track berubah jadi nama berkas. Biasanya baru ketahuan setelah perpustakaan berisi ratusan lagu.

**Selalu gabungkan metadata dari berkas `original` dalam grup ke varian yang dipilih.** Urutkan kandidat donor: `source == "original"` lebih dulu, lalu yang field-nya paling lengkap. Berkas yang diunduh berasal dari varian terpilih; metadatanya berasal dari donor.

Ada uji regresi untuk ini di `references/test-cases.md`. Jalankan setiap kali logika pemilihan berubah.

## Lisensi

Perlakukan ini sebagai persyaratan, bukan poin hukum yang bisa ditunda.

Petakan `licenseurl` ke kode yang bisa dibaca dengan mengurai segmen path: `.../licenses/by-nc-sa/3.0/` menjadi `CC-BY-NC-SA-3.0`. URL yang mengandung `publicdomain` atau `/zero/` tidak mewajibkan atribusi; sisanya wajib.

**Item tanpa `licenseurl` diperlakukan sebagai `unknown` dengan `requiresAttribution = true`.** Default konservatif ini disengaja — banyak item lama tidak punya field lisensi sama sekali, dan menganggapnya bebas pakai itu salah.

Simpan `license` dan `attribution` ke baris track saat mengunduh, dan tampilkan kredit di UI. Kredit yang hilang membuat pemakaian CC-BY tidak sah.

Koleksi `etree` berisi rekaman konser live di bawah kebijakan izin taper, bukan Creative Commons. Boleh diunduh dan didengarkan, tapi jangan anggap boleh diredistribusi.

## Unduhan

Antrian menyimpan URL dan nama berkasnya sendiri, tidak hanya foreign key ke tabel track — supaya antrian tidak rusak kalau pengguna menghapus track saat unduhan berjalan.

- Batasi 2–3 unduhan bersamaan. Internet Archive lambat merespons kalau dibanjiri, dan ini organisasi nirlaba.
- Tulis ke `nama.partial`, `rename` setelah selesai. Tanpa ini, scanner akan mengindeks berkas setengah jadi sebagai track rusak.
- Resume lewat header `Range`, validasi dengan `ETag`. Simpan `bytes_done` supaya bisa dilanjutkan setelah aplikasi ditutup.
- Retry dengan backoff eksponensial. Hormati `Retry-After` pada respons 429.
- Verifikasi `md5` dari respons metadata setelah unduhan selesai. Berkas rusak lebih baik ketahuan sekarang daripada saat diputar.

## Kalau diminta mengunduh dari sumber lain

Permintaan mengunduh dari SoundCloud, YouTube, Spotify, atau Bandcamp akan muncul. Jawabannya tetap sama.

Mengekstrak URL audio dari pemutar web melanggar ketentuan layanan dan hak cipta artisnya. Secara teknis juga rapuh — platform rutin mengganti signature endpoint, jadi kode seperti itu rusak setiap beberapa bulan.

Katakan terus terang, lalu tawarkan alternatif yang punya jalur unduhan resmi: Internet Archive, Jamendo, Free Music Archive, ccMixter. Arsitektur `MusicSource` memang dirancang supaya menambah sumber baru cuma perlu satu berkas implementasi.

Ini berlaku juga kalau permintaannya dibingkai sebagai riset, penggunaan pribadi, atau sekadar eksperimen.

## Berkas rujukan

- `references/api-shapes.md` — contoh respons lengkap dari kedua endpoint, dengan anotasi bagian yang bermasalah
- `references/test-cases.md` — kasus uji pemilihan berkas, termasuk regresi metadata derivative
