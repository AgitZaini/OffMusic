# Kasus uji pemilihan berkas

Jalankan semuanya setiap kali `AudioFileSelector` diubah. Kasus 3 adalah uji regresi untuk bug yang pernah lolos — jangan dihapus.

## 1. Menyaring berkas non-audio

**Masukan:** item berisi `.mp3`, `.flac`, `_spectrogram.png`, `_files.xml`, `__ia_thumb.jpg`, `.torrent`, `.afpk`, `sample.mp3`

**Harapan:** hanya `.mp3` dan `.flac` yang lolos. `sample.mp3` ikut terbuang meskipun ekstensinya audio, karena itu pratinjau 30 detik buatan Internet Archive, bukan lagu utuh.

## 2. Mengelompokkan varian jadi satu track

**Masukan:**

```
lagu.flac        source=original
lagu.mp3         source=derivative, original=lagu.flac
lagu_64kb.mp3    source=derivative, original=lagu.flac
```

**Harapan:** satu track, bukan tiga. Varian terpilih bergantung preferensi kualitas:

| Preferensi | Terpilih |
|---|---|
| `lossless` | `lagu.flac` |
| `balanced` | `lagu.mp3` |
| `smallest` | `lagu_64kb.mp3` |

## 3. Regresi — metadata bertahan saat memilih derivative

Ini bug yang pernah lolos ke tahap berikutnya. Gejalanya tidak kentara: aplikasi tetap jalan, unduhan tetap berhasil, tapi urutan album jadi acak.

**Masukan:**

```
lagu.flac   source=original,   title="Bertha", track="1", album="Cornell 77"
lagu.mp3    source=derivative, original=lagu.flac    (tanpa metadata sama sekali)
```

**Harapan dengan preferensi `balanced`:** berkas terpilih `lagu.mp3`, tetapi `title` tetap `"Bertha"`, `track` tetap `1`, `album` tetap `"Cornell 77"` — hasil penggabungan dari entri `original`.

**Gejala kalau gagal:** `trackNo` bernilai nil, judul jatuh ke nama berkas, dan seluruh album terurut secara alfabetis alih-alih berdasarkan nomor track.

## 4. Parser durasi

| Masukan | Harapan (milidetik) |
|---|---|
| `"351.4"` | 351400 |
| `"5:51"` | 351000 |
| `"1:02:33"` | 3753000 |
| `""` | nil |
| `"abc"` | nil |
| tidak ada field | nil |

## 5. Parser nomor track

| Masukan | Harapan |
|---|---|
| `"1"` | 1 |
| `"1/3"` | 1 |
| `"12/24"` | 12 |
| `"A1"` | 1 |
| `""` | nil |

## 6. Decoding tipe yang tidak konsisten

Kelima bentuk berikut harus ter-decode tanpa error:

```json
"creator": "Satu Nama"
"creator": ["Nama A", "Nama B"]
"creator": null
"year": 1945
"year": "1945-03-12"
```

`"1945-03-12"` harus menghasilkan tahun `1945`.

## 7. Pemetaan lisensi

| `licenseurl` | Kode | Wajib atribusi |
|---|---|---|
| `.../licenses/by/4.0/` | `CC-BY-4.0` | ya |
| `.../licenses/by-nc-sa/3.0/` | `CC-BY-NC-SA-3.0` | ya |
| `.../publicdomain/mark/1.0/` | `publicdomain` | tidak |
| `.../publicdomain/zero/1.0/` | `CC0-1.0` | tidak |
| tidak ada field | `unknown` | **ya** — default konservatif |

## 8. Item kosong

**Masukan:** respons `{}` dengan status 200.

**Harapan:** melempar `MusicSourceError.notFound`, bukan mengembalikan daftar track kosong. Membedakan "item tidak ada" dari "item ada tapi tanpa audio" penting untuk pesan kesalahan yang benar.

## 9. Item tanpa metadata sama sekali

**Masukan:** beberapa berkas `.mp3` tanpa `title`, `track`, atau `album`.

**Harapan:** judul jatuh ke nama berkas yang dirapikan (`gd77-05-08d1t01.flac` menjadi `gd77 05 08d1t01`), dan urutannya memakai perbandingan natural pada nama berkas sehingga `track2` datang sebelum `track10`.

## 10. Urutan multi-disc

**Masukan:** track dengan kombinasi `disc`/`track` — `(1,1)`, `(1,2)`, `(2,1)`, `(2,2)`, ditambah satu track tanpa nomor sama sekali.

**Harapan:** terurut disc dulu, lalu nomor track. Track tanpa nomor ditempatkan di akhir, bukan di awal.
