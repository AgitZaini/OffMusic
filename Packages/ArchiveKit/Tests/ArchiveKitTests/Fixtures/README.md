Fixture JSON dari `api-shapes.md` ditaruh di sini dan dimuat lewat
`Bundle.module`. Seluruh uji ArchiveKit harus jalan **tanpa jaringan**.

Pemanggilan sungguhan ke archive.org ditaruh terpisah dan ditandai
`.tags(.jaringan)` agar bisa dilewati di CI.
