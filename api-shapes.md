# Bentuk respons API Internet Archive

Contoh nyata dari kedua endpoint, dengan tanda pada bagian yang menjebak.

## Daftar isi

- [Pencarian](#pencarian)
- [Metadata item](#metadata-item)
- [Nilai `format` yang pernah ditemui](#nilai-format-yang-pernah-ditemui)
- [Koleksi yang relevan](#koleksi-yang-relevan)
- [URL unduhan](#url-unduhan)

---

## Pencarian

```
GET https://archive.org/advancedsearch.php
    ?q=mediatype%3Aaudio+AND+jazz
    &fl[]=identifier&fl[]=title&fl[]=creator&fl[]=licenseurl&fl[]=year
    &rows=40&page=1&output=json
```

```json
{
  "responseHeader": { "status": 0, "QTime": 12 },
  "response": {
    "numFound": 18432,
    "start": 0,
    "docs": [
      {
        "identifier": "IbertEscales",
        "title": "IBERT: Escales",
        "creator": "Artur Rodzinski, conductor",
        "collection": ["78rpm", "audio_music"],
        "licenseurl": "http://creativecommons.org/licenses/by-nc-sa/3.0/",
        "year": "1945",
        "downloads": 3421
      }
    ]
  }
}
```

Yang perlu diperhatikan:

- `creator` di sini String, tapi pada item lain bisa `["A", "B"]`. Begitu juga `subject`, `collection`, dan `licenseurl`.
- `year` String di sini, tapi bisa Int pada dokumen lain. Bisa juga berupa tanggal penuh (`"1945-03-12"`) — ambil empat digit pertama.
- `docs` bisa tidak memuat field yang diminta sama sekali kalau item tidak punya nilainya. Semua field selain `identifier` harus opsional.
- Batas paginasi terurut: 10.000 baris. Lewat itu, gunakan endpoint `scrape` berbasis cursor.

### Query yang berguna

```
mediatype:audio AND collection:netlabels AND licenseurl:[* TO *]
mediatype:audio AND creator:("Nine Inch Nails")
(mediatype:audio OR mediatype:etree) AND collection:etree AND date:[1977-01-01 TO 1977-12-31]
```

`licenseurl:[* TO *]` menyaring hanya item yang punya field lisensi — berguna kalau ingin memastikan atribusinya jelas.

### `mediatype:audio` saja tidak cukup

Item di koleksi `etree` bermediatype **`etree`**, bukan `audio`. Menyaring hanya dengan `mediatype:audio` membuat seluruh koleksi rekaman konser — sekitar 300.000 item — tidak pernah muncul di hasil pencarian:

```
q=mediatype:audio AND collection:etree                        → numFound: 0
q=(mediatype:audio OR mediatype:etree) AND collection:etree   → numFound: 292970
```

Karena itu `InternetArchiveSource` selalu memakai `(mediatype:audio OR mediatype:etree)`. Versi sebelumnya dari contoh ketiga di atas memakai `mediatype:audio AND collection:etree` dan mengembalikan nol hasil — sudah diperbaiki.

---

## Metadata item

```
GET https://archive.org/metadata/IbertEscales
```

```json
{
  "created": 1494813607,
  "dir": "/28/items/IbertEscales",
  "files": [
    {
      "name": "01.I.Palermo.mp3",
      "source": "original",
      "format": "VBR MP3",
      "length": "351.4",
      "size": "8419768",
      "md5": "7c2c00ee00c1e4b2e0f2f51a50fa0259",
      "title": "01. I. Palermo",
      "album": "IBERT: Escales",
      "genre": "classical",
      "track": "1/3",
      "artist": "Artur Rodzinski, New York Philharmonic Orchestra"
    },
    {
      "name": "01.I.Palermo.flac",
      "source": "derivative",
      "original": "01.I.Palermo.mp3",
      "format": "Flac",
      "length": "351.4",
      "size": "31000000"
    }
  ],
  "files_count": 12,
  "item_size": 20490899,
  "metadata": {
    "identifier": "IbertEscales",
    "mediatype": "audio",
    "collection": ["78rpm", "audio_music"],
    "title": "IBERT: Escales",
    "creator": "Artur Rodzinski, conductor",
    "licenseurl": "http://creativecommons.org/licenses/by-nc-sa/3.0/",
    "date": "1945",
    "year": "1945"
  },
  "server": "ia800504.us.archive.org",
  "workable_servers": ["ia800504.us.archive.org", "ia600504.us.archive.org"]
}
```

Perhatikan perbedaan antara dua entri `files` di atas — inilah inti masalahnya:

| Field | `.mp3` (original) | `.flac` (derivative) |
|---|---|---|
| `title` | ada | **hilang** |
| `track` | ada | **hilang** |
| `album` | ada | **hilang** |
| `artist` | ada | **hilang** |
| `format` | ada | ada |
| `size` | ada | ada |

Kalau preferensi kualitas memilih `.flac`, seluruh kolom kiri hilang. Gabungkan dari entri `original` sebelum memetakan ke model domain.

Catatan lain:

- Item yang tidak ada mengembalikan `{}` dengan status **200**, bukan 404.
- `dir` dan `server` bisa dipakai membangun URL langsung ke server penyimpanan, tapi **jangan** — server bisa berpindah. Selalu pakai `archive.org/download/...` yang akan meneruskan ke server yang benar.
- Dalam satu item, sebagian berkas bisa punya metadata lengkap dan sebagian tidak, tergantung cara pengunggahnya.

---

## Nilai `format` yang pernah ditemui

Audio:

```
Flac                24bit Flac          Shorten
VBR MP3             128Kbps MP3         64Kbps MP3          32Kbps MP3
Ogg Vorbis          MPEG-4 Audio        AIFF                WAVE
```

Bukan audio — saring semuanya:

```
Metadata            Item Tile           PNG                 JPEG
Archive BitTorrent  Columbia Peaks      Spectrogram
Essentia High GPU   Essentia Low GPU    Text                Web Page
```

Daftar ini tidak lengkap. Perlakukan `format` tak dikenal sebagai peringkat menengah dan tetap andalkan pemeriksaan ekstensi berkas sebagai penentu akhir.

---

## Koleksi yang relevan

| Koleksi | Isi | Catatan lisensi |
|---|---|---|
| `etree` | Rekaman konser live | Kebijakan izin taper, **bukan** CC. Boleh diunduh, tidak boleh diredistribusi. Ber-`mediatype: etree` — lihat catatan di atas. |
| `audio_music` | Musik umum | Bervariasi — periksa `licenseurl` per item |
| `netlabels` | Rilisan netlabel | Umumnya CC, metadatanya relatif rapi |
| `78rpm` | Digitalisasi piringan 78 rpm | Banyak yang domain publik |
| `opensource_audio` | Unggahan komunitas | Kualitas metadata paling tidak konsisten |

---

## URL unduhan

```
https://archive.org/download/{identifier}/{filename}
```

Nama berkas wajib di-percent-encode — banyak yang mengandung spasi, tanda kurung, koma, dan tanda kutip.

Server mendukung header `Range`, jadi unduhan bisa dilanjutkan. Konfirmasi lewat `Accept-Ranges: bytes` pada respons, dan simpan `ETag` untuk memvalidasi bahwa berkas tidak berubah di antara percobaan.
