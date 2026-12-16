package weather

// Kind adalah jenis peringatan cuaca yang bisa dikirim.
type Kind string

const (
	KindRainSoon  Kind = "rain_soon"  // hujan diperkirakan segera
	KindStorm     Kind = "storm"      // badai / petir
	KindHeavyRain Kind = "heavy_rain" // hujan lebat
	KindWind      Kind = "wind"       // angin kencang
)

// Severity adalah tingkat keparahan sebuah peringatan.
type Severity string

const (
	SeverityInfo    Severity = "info"
	SeverityWarning Severity = "warning"
)

// Target adalah satu tunanetra beserta lokasi terakhir yang diketahui.
type Target struct {
	UserID string
	Lat    float64
	Lon    float64
}

// Snapshot adalah ringkasan kondisi cuaca dari Open-Meteo, sudah diringkas
// ke angka-angka yang dipakai aturan, supaya evaluate() tidak bergantung
// pada bentuk mentah respons API.
type Snapshot struct {
	NowCode      int     // kode cuaca saat ini (WMO)
	NowWindKmh   float64 // kecepatan angin saat ini (km/jam)
	NowPrecipMm  float64 // curah hujan saat ini (mm)
	SoonPrecipMm float64 // curah hujan terbesar 60 menit ke depan (mm)
	RainChance   int     // peluang hujan terbesar beberapa jam ke depan (%)
	SoonWindKmh  float64 // kecepatan angin terbesar beberapa jam ke depan (km/jam)
	SoonCode     int     // kode cuaca terburuk beberapa jam ke depan (WMO)
}

// Alert adalah satu peringatan siap kirim.
type Alert struct {
	Kind     Kind
	Severity Severity
	Title    string
	Message  string
}

// State adalah kondisi peringatan terakhir seorang pengguna (tabel
// weather_alert_state). Dipakai untuk menegakkan jeda antar-peringatan.
type State struct {
	UserID       string
	LastKind     string
	LastSeverity string

	// SinceLastSeconds adalah umur peringatan terakhir dalam detik, dihitung
	// di database supaya bebas masalah zona waktu (kolomnya timestamp tanpa
	// zona waktu). nil kalau pengguna belum pernah menerima peringatan.
	SinceLastSeconds *float64
}
