import Foundation
import GRDB

/// Migrasi skema database.
///
/// **Aturan yang tidak boleh dilanggar:** migrasi yang sudah pernah dirilis
/// bersifat **beku**. Jangan pernah mengedit isi `v1` — database pengguna yang
/// sudah terpasang menjalankan versi lama, dan mengubahnya membuat instalasi
/// baru dan lama berbeda diam-diam. Perubahan skema berikutnya masuk sebagai
/// `v2`, `v3`, dan seterusnya.
///
/// `schema.sql` di akar repo tetap dipelihara agar cocok untuk instalasi baru.
/// `MigrationTests.migrationMatchesSchemaFile` membandingkan keduanya objek per
/// objek, jadi kalau salah satunya berubah tanpa yang lain, uji itu gagal.
public enum Migrations {

    public static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        // Selama pengembangan, mengubah migrasi yang sudah jalan lebih praktis
        // daripada menghapus database. Matikan sebelum rilis pertama.
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("v1") { db in
            try db.execute(sql: v1)
        }

        migrator.registerMigration("v2-download-md5") { db in
            try db.execute(sql: v2)
        }

        migrator.registerMigration("v3-folder-bookmark") { db in
            try db.execute(sql: v3)
        }

        return migrator
    }

    /// Menyimpan md5 yang dilaporkan respons metadata Internet Archive, supaya
    /// berkas bisa diverifikasi setelah unduhan selesai.
    ///
    /// Nilainya diketahui saat pekerjaan dimasukkan ke antrian, jauh sebelum
    /// unduhannya jalan — kalau tidak disimpan di baris antrian, ia hilang
    /// begitu aplikasi ditutup, dan berkas rusak baru ketahuan saat diputar.
    static let v2 = """
        ALTER TABLE downloads ADD COLUMN expected_md5 TEXT;
        """

    /// Menyimpan bookmark security-scoped untuk tiap folder perpustakaan.
    ///
    /// Path saja tidak cukup di aplikasi yang disandbox: path hanya teks,
    /// sementara izin membacanya diberikan sistem lewat panel pemilih berkas dan
    /// hilang begitu aplikasi berhenti. Ini menyangkut macOS yang disandbox
    /// maupun iOS. NULL berarti folder yang tidak butuh bookmark — misalnya
    /// folder milik aplikasi sendiri.
    static let v3 = """
        ALTER TABLE library_folders ADD COLUMN bookmark BLOB;
        """

    /// Snapshot beku dari `schema.sql` per 2026-08-05. Jangan diedit.
    ///
    /// PRAGMA sengaja tidak ikut: `journal_mode`, `foreign_keys`, dan
    /// `synchronous` adalah setelan koneksi, bukan bagian skema — lihat
    /// `LibraryDatabase.makeConfiguration()`.
    static let v1 = """
-- ============================================================
-- Skema database aplikasi musik offline
-- SQLite 3.35+ (butuh FTS5 dan STRICT tables)
-- ============================================================

-- ============================================================
-- 1. ENTITAS INTI
-- ============================================================

CREATE TABLE artists (
    id              INTEGER PRIMARY KEY,
    name            TEXT    NOT NULL,
    -- nama ternormalisasi untuk matching: lowercase, tanpa "The ", tanpa tanda baca
    sort_name       TEXT    NOT NULL,
    created_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

CREATE UNIQUE INDEX idx_artists_sort ON artists(sort_name);

CREATE TABLE albums (
    id              INTEGER PRIMARY KEY,
    title           TEXT    NOT NULL,
    sort_title      TEXT    NOT NULL,

    -- PENTING: album artist, bukan track artist.
    -- Inilah yang mencegah kompilasi "Various Artists" pecah berantakan.
    artist_id       INTEGER REFERENCES artists(id) ON DELETE SET NULL,

    year            INTEGER,
    total_tracks    INTEGER,
    total_discs     INTEGER DEFAULT 1,
    is_compilation  INTEGER NOT NULL DEFAULT 0,   -- boolean 0/1

    artwork_path    TEXT,                          -- path cache di disk, bukan blob
    artwork_hash    TEXT,                          -- deteksi perubahan artwork

    created_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

-- Kunci grouping album: kombinasi album artist + judul.
-- Tanpa ini, dua album berbeda berjudul "Greatest Hits" akan menyatu.
CREATE UNIQUE INDEX idx_albums_identity ON albums(sort_title, COALESCE(artist_id, -1));
CREATE INDEX idx_albums_artist ON albums(artist_id);

CREATE TABLE tracks (
    id              INTEGER PRIMARY KEY,
    title           TEXT    NOT NULL,
    sort_title      TEXT    NOT NULL,

    album_id        INTEGER REFERENCES albums(id)  ON DELETE SET NULL,
    artist_id       INTEGER REFERENCES artists(id) ON DELETE SET NULL,

    track_no        INTEGER,
    disc_no         INTEGER DEFAULT 1,
    duration_ms     INTEGER NOT NULL DEFAULT 0,
    year            INTEGER,
    genre           TEXT,

    -- ---- File fisik ----
    -- NULL berarti track belum ter-download (hasil browse Internet Archive
    -- yang disimpan, tapi audionya belum ada di disk).
    file_path       TEXT,
    file_size       INTEGER,
    file_mtime      INTEGER,          -- untuk rescan inkremental: skip jika tak berubah
    content_hash    TEXT,             -- hash 1 MB pertama; deteksi file pindah folder

    -- ---- Format audio ----
    codec           TEXT,             -- 'mp3' | 'flac' | 'aac' | 'opus' | 'vorbis'
    bitrate         INTEGER,
    sample_rate     INTEGER,
    channels        INTEGER,

    -- ---- ReplayGain (normalisasi volume) ----
    gain_track      REAL,
    gain_album      REAL,
    peak_track      REAL,

    -- ---- Asal-usul / provenance ----
    source          TEXT    NOT NULL DEFAULT 'local',  -- 'local' | 'archive_org'
    source_id       TEXT,             -- identifier IA, contoh: 'gd1977-05-08.sbd.hicks'
    source_file     TEXT,             -- nama file di dalam item IA
    source_url      TEXT,
    license         TEXT,             -- 'CC-BY-3.0', 'publicdomain', dst.
    attribution     TEXT,             -- teks kredit yang WAJIB ditampilkan untuk CC-BY

    -- ---- Statistik ----
    play_count      INTEGER NOT NULL DEFAULT 0,
    skip_count      INTEGER NOT NULL DEFAULT 0,
    last_played_at  INTEGER,
    is_favorite     INTEGER NOT NULL DEFAULT 0,

    added_at        INTEGER NOT NULL DEFAULT (unixepoch()),
    updated_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

CREATE UNIQUE INDEX idx_tracks_path   ON tracks(file_path) WHERE file_path IS NOT NULL;
CREATE UNIQUE INDEX idx_tracks_source ON tracks(source, source_id, source_file)
    WHERE source_id IS NOT NULL;
CREATE INDEX idx_tracks_album    ON tracks(album_id, disc_no, track_no);
CREATE INDEX idx_tracks_artist   ON tracks(artist_id);
CREATE INDEX idx_tracks_added    ON tracks(added_at DESC);
CREATE INDEX idx_tracks_favorite ON tracks(is_favorite) WHERE is_favorite = 1;

-- Track yang sudah tersedia offline. Inilah "satu sumber kebenaran"
-- yang bikin UI tidak perlu peduli asal lagunya dari mana.
CREATE INDEX idx_tracks_playable ON tracks(id) WHERE file_path IS NOT NULL;

-- Relasi many-to-many untuk featuring artist ("A feat. B")
CREATE TABLE track_artists (
    track_id        INTEGER NOT NULL REFERENCES tracks(id)  ON DELETE CASCADE,
    artist_id       INTEGER NOT NULL REFERENCES artists(id) ON DELETE CASCADE,
    role            TEXT    NOT NULL DEFAULT 'primary',  -- 'primary'|'featured'|'remixer'
    position        INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (track_id, artist_id, role)
) STRICT;

-- ============================================================
-- 2. PENCARIAN (FTS5)
-- ============================================================

-- rowid tabel ini SELALU sama dengan tracks.id. Keduanya INTEGER PRIMARY KEY,
-- jadi tidak perlu tabel jembatan — cukup JOIN v_tracks ON id = f.rowid.
--
-- contentless_delete = 1 WAJIB ada: tanpa itu SQLite menolak DELETE pada tabel
-- contentless dengan error "cannot DELETE from contentless fts5 table".
-- Butuh SQLite 3.43+.
CREATE VIRTUAL TABLE tracks_fts USING fts5(
    title,
    artist_name,
    album_title,
    content = '',              -- contentless: hemat ruang, kita isi manual
    contentless_delete = 1,
    tokenize = "unicode61 remove_diacritics 2"
);

-- ============================================================
-- 3. PLAYLIST
-- ============================================================

CREATE TABLE playlists (
    id              INTEGER PRIMARY KEY,
    name            TEXT    NOT NULL,
    description     TEXT,
    artwork_path    TEXT,
    is_smart        INTEGER NOT NULL DEFAULT 0,
    smart_rules     TEXT,             -- JSON, hanya diisi kalau is_smart = 1
    created_at      INTEGER NOT NULL DEFAULT (unixepoch()),
    updated_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

CREATE TABLE playlist_tracks (
    playlist_id     INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    track_id        INTEGER NOT NULL REFERENCES tracks(id)    ON DELETE CASCADE,
    -- REAL, bukan INTEGER: sisip track di tengah tanpa menulis ulang seluruh baris.
    -- Sisip antara 1.0 dan 2.0 cukup pakai 1.5
    position        REAL    NOT NULL,
    added_at        INTEGER NOT NULL DEFAULT (unixepoch()),
    PRIMARY KEY (playlist_id, track_id)
) STRICT;

CREATE INDEX idx_playlist_order ON playlist_tracks(playlist_id, position);

-- ============================================================
-- 4. FOLDER YANG DI-SCAN
-- ============================================================

CREATE TABLE library_folders (
    id              INTEGER PRIMARY KEY,
    path            TEXT    NOT NULL UNIQUE,
    is_watched      INTEGER NOT NULL DEFAULT 1,
    last_scan_at    INTEGER,
    added_at        INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

-- ============================================================
-- 5. ANTRIAN DOWNLOAD (Internet Archive)
-- ============================================================

CREATE TABLE downloads (
    id              INTEGER PRIMARY KEY,
    track_id        INTEGER REFERENCES tracks(id) ON DELETE CASCADE,

    -- Info sumber (disimpan terpisah agar antrian tetap utuh
    -- meskipun baris track dihapus di tengah proses)
    source          TEXT    NOT NULL DEFAULT 'archive_org',
    identifier      TEXT    NOT NULL,     -- IA identifier
    file_name       TEXT    NOT NULL,     -- nama file dalam item
    url             TEXT    NOT NULL,
    display_title   TEXT    NOT NULL,     -- untuk ditampilkan di UI antrian

    dest_path       TEXT    NOT NULL,     -- tujuan akhir
    temp_path       TEXT    NOT NULL,     -- ditulis ke .partial dulu

    status          TEXT    NOT NULL DEFAULT 'queued'
                    CHECK (status IN ('queued','downloading','paused',
                                      'completed','failed','cancelled')),
    priority        INTEGER NOT NULL DEFAULT 0,

    bytes_total     INTEGER,
    bytes_done      INTEGER NOT NULL DEFAULT 0,
    supports_range  INTEGER NOT NULL DEFAULT 1,   -- bisa di-resume?
    etag            TEXT,                          -- validasi saat resume

    attempts        INTEGER NOT NULL DEFAULT 0,
    max_attempts    INTEGER NOT NULL DEFAULT 5,
    next_retry_at   INTEGER,                       -- exponential backoff
    error_message   TEXT,

    created_at      INTEGER NOT NULL DEFAULT (unixepoch()),
    started_at      INTEGER,
    completed_at    INTEGER
) STRICT;

CREATE UNIQUE INDEX idx_downloads_target ON downloads(source, identifier, file_name)
    WHERE status NOT IN ('completed','cancelled');
-- Query utama worker: ambil pekerjaan berikutnya
CREATE INDEX idx_downloads_queue ON downloads(status, priority DESC, created_at)
    WHERE status IN ('queued','failed');

-- Cache metadata item Internet Archive.
-- Menghindari hit API berulang saat user bolak-balik membuka item yang sama.
CREATE TABLE ia_items (
    identifier      TEXT PRIMARY KEY,
    title           TEXT,
    creator         TEXT,
    collection      TEXT,
    date            TEXT,
    license_url     TEXT,
    description     TEXT,
    files_json      TEXT,             -- respons mentah endpoint /metadata
    fetched_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

-- ============================================================
-- 6. RIWAYAT PUTAR
-- ============================================================

CREATE TABLE play_history (
    id              INTEGER PRIMARY KEY,
    track_id        INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
    played_at       INTEGER NOT NULL DEFAULT (unixepoch()),
    ms_played       INTEGER NOT NULL DEFAULT 0,
    completed       INTEGER NOT NULL DEFAULT 0,   -- >90% durasi = 1
    context_type    TEXT,             -- 'album'|'playlist'|'artist'|'search'|'shuffle'
    context_id      INTEGER
) STRICT;

CREATE INDEX idx_history_time  ON play_history(played_at DESC);
CREATE INDEX idx_history_track ON play_history(track_id, played_at DESC);

-- ============================================================
-- 7. STATE PEMUTAR (lanjut di titik yang sama setelah app ditutup)
-- ============================================================

CREATE TABLE player_state (
    id              INTEGER PRIMARY KEY CHECK (id = 1),   -- baris tunggal
    current_track   INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
    position_ms     INTEGER NOT NULL DEFAULT 0,
    volume          REAL    NOT NULL DEFAULT 1.0,
    shuffle         INTEGER NOT NULL DEFAULT 0,
    repeat_mode     TEXT    NOT NULL DEFAULT 'off'
                    CHECK (repeat_mode IN ('off','all','one')),
    queue_json      TEXT,
    updated_at      INTEGER NOT NULL DEFAULT (unixepoch())
) STRICT;

INSERT INTO player_state (id) VALUES (1);

CREATE TABLE settings (
    key             TEXT PRIMARY KEY,
    value           TEXT NOT NULL
) STRICT;

-- ============================================================
-- 8. VIEW BANTUAN
-- ============================================================

-- View utama untuk semua tampilan daftar lagu.
-- UI cukup query ini; tidak perlu tahu track berasal dari
-- scan lokal atau hasil download Internet Archive.
CREATE VIEW v_tracks AS
SELECT
    t.id,
    t.title,
    t.track_no,
    t.disc_no,
    t.duration_ms,
    t.year,
    t.genre,
    t.file_path,
    t.is_favorite,
    t.play_count,
    t.last_played_at,
    t.source,
    t.license,
    t.attribution,
    (t.file_path IS NOT NULL) AS is_offline,
    a.id   AS artist_id,
    a.name AS artist_name,
    al.id  AS album_id,
    al.title AS album_title,
    al.artwork_path
FROM tracks t
LEFT JOIN artists a  ON a.id  = t.artist_id
LEFT JOIN albums  al ON al.id = t.album_id;

-- Ringkasan album untuk tampilan grid
CREATE VIEW v_albums AS
SELECT
    al.id,
    al.title,
    al.year,
    al.artwork_path,
    al.is_compilation,
    ar.name AS artist_name,
    COUNT(t.id) AS track_count,
    SUM(t.duration_ms) AS total_duration_ms,
    SUM(CASE WHEN t.file_path IS NOT NULL THEN 1 ELSE 0 END) AS offline_count
FROM albums al
LEFT JOIN artists ar ON ar.id = al.artist_id
LEFT JOIN tracks  t  ON t.album_id = al.id
GROUP BY al.id;

-- ============================================================
-- 9. TRIGGER
-- ============================================================

-- Kedua syarat WHEN diperlukan, masing-masing untuk alasan berbeda:
--
--   NEW.updated_at = OLD.updated_at
--     Menghormati pemanggil yang sengaja menetapkan updated_at sendiri
--     (misalnya scanner yang menyalin mtime berkas). Kalau kolomnya ikut
--     diubah oleh pemanggil, trigger tidak boleh menimpanya.
--
--   NEW.updated_at <> unixepoch()
--     Memutus rekursi. Syarat pertama saja TIDAK cukup: unixepoch()
--     bergranularitas satu detik, jadi kalau baris ditulis pada detik yang
--     sama dengan nilai updated_at lamanya, UPDATE dari dalam trigger
--     menghasilkan nilai yang sama persis, syarat pertama tetap benar, dan
--     trigger memanggil dirinya sendiri sampai "too many levels of trigger
--     recursion" — hanya kalau PRAGMA recursive_triggers menyala.
--     Syarat ini juga membuat trigger melewati baris yang stempel waktunya
--     memang sudah mutakhir, jadi tidak ada penulisan sia-sia.
CREATE TRIGGER trg_tracks_updated
AFTER UPDATE ON tracks
FOR EACH ROW
WHEN NEW.updated_at = OLD.updated_at AND NEW.updated_at <> unixepoch()
BEGIN
    UPDATE tracks SET updated_at = unixepoch() WHERE id = NEW.id;
END;

-- Hapus baris FTS ketika track dihapus.
-- BEFORE, bukan AFTER: pada AFTER DELETE, cascade foreign key sudah berjalan
-- lebih dulu, jadi baris apa pun yang mau dirujuk di sini sudah lenyap.
CREATE TRIGGER trg_tracks_fts_delete
BEFORE DELETE ON tracks
FOR EACH ROW
BEGIN
    DELETE FROM tracks_fts WHERE rowid = OLD.id;
END;

-- ============================================================
"""
}
