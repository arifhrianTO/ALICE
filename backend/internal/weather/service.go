package weather

import (
	"context"
	"log"
	"time"
)

// Semua pengaturan fitur ini sengaja di-hardcode sebagai konstanta.
// Untuk menyetel ulang cukup ubah nilai di sini lalu jalankan ulang server.
const (
	checkInterval      = 15 * time.Minute // seberapa sering cuaca dicek
	alertCooldown      = 6 * time.Hour    // jeda minimum antar-peringatan
	locationMaxAge     = 2 * time.Hour    // umur maksimal lokasi last_seen_at
	rainChancePct      = 60               // ambang peluang hujan (%)
	windKmh            = 40.0             // ambang angin kencang (km/jam)
	rainLookaheadHours = 3                // berapa jam ke depan diperiksa
)

const alertTitle = "Peringatan Cuaca"

const (
	msgRainSoon  = "Peringatan cuaca. Sebentar lagi hujan di sekitar Anda. Sebaiknya segera mencari tempat berteduh atau siapkan payung."
	msgStorm     = "Peringatan cuaca. Ada potensi badai atau petir di sekitar Anda. Sebaiknya segera mencari tempat aman dan hindari area terbuka."
	msgHeavyRain = "Peringatan cuaca. Hujan lebat diperkirakan di sekitar Anda. Berhati-hatilah dan cari tempat berteduh."
	msgWind      = "Peringatan cuaca. Angin kencang diperkirakan di sekitar Anda. Berhati-hatilah saat berjalan."
)

// params mengumpulkan ambang aturan supaya evaluate() mudah diuji.
type params struct {
	rainChancePct int
	windKmh       float64
}

func defaultParams() params {
	return params{rainChancePct: rainChancePct, windKmh: windKmh}
}

// Notifier mengirim satu push ke semua perangkat milik satu pengguna.
// notification.Service sudah memenuhi interface ini apa adanya.
type Notifier interface {
	NotifyUser(ctx context.Context, userID, title, body string, data map[string]string) error
}

// Service adalah logika bisnis peringatan cuaca.
type Service struct {
	repo     Repository
	notifier Notifier
	meteo    *openMeteoClient
	params   params
}

// NewService merakit Service. notifier boleh nil (pengiriman dimatikan);
// pemeriksaan cuaca tetap berjalan tanpa mengirim apa pun.
func NewService(repo Repository, notifier Notifier) *Service {
	return &Service{
		repo:     repo,
		notifier: notifier,
		meteo:    newOpenMeteoClient(),
		params:   defaultParams(),
	}
}

// RunOnce memeriksa seluruh tunanetra yang lokasinya masih segar.
// Kegagalan satu pengguna tidak menghentikan pengguna lain.
func (s *Service) RunOnce(ctx context.Context) {
	targets, err := s.repo.ListLocations(ctx, locationMaxAge)
	if err != nil {
		log.Printf("[cuaca] gagal mengambil daftar lokasi: %v", err)
		return
	}
	if len(targets) == 0 {
		return
	}

	now := time.Now()
	for _, t := range targets {
		if ctx.Err() != nil {
			return
		}
		if err := s.checkUser(ctx, t, now); err != nil {
			log.Printf("[cuaca] gagal memeriksa %s: %v", t.UserID, err)
		}
	}
}

// checkUser mengambil cuaca satu titik, mengevaluasi aturan, lalu mengirim
// peringatan kalau lolos masa jeda.
func (s *Service) checkUser(ctx context.Context, t Target, now time.Time) error {
	snap, err := s.meteo.fetchSnapshot(ctx, t.Lat, t.Lon)
	if err != nil {
		return err
	}

	alert := pickAlert(evaluate(snap, s.params))
	if alert == nil {
		return nil
	}

	state, err := s.repo.GetState(ctx, t.UserID)
	if err != nil {
		return err
	}
	if !shouldSend(state) {
		return nil
	}
	if s.notifier == nil {
		return nil
	}

	data := map[string]string{
		"type":     "weather_alert",
		"kind":     string(alert.Kind),
		"severity": string(alert.Severity),
		// Teks lengkap ikut di data karena aplikasi hanya membaca bagian data
		// FCM (bukan notification.body) saat aplikasi sedang di depan.
		"message": alert.Message,
	}
	if err := s.notifier.NotifyUser(ctx, t.UserID, alert.Title, alert.Message, data); err != nil {
		return err
	}

	return s.repo.SaveAlert(ctx, t.UserID, alert.Kind, alert.Severity, now)
}

// evaluate mengubah Snapshot menjadi daftar peringatan yang berlaku.
func evaluate(s Snapshot, p params) []Alert {
	var alerts []Alert

	if isStorm(s.NowCode) || isStorm(s.SoonCode) {
		alerts = append(alerts, Alert{
			Kind:     KindStorm,
			Severity: SeverityWarning,
			Title:    alertTitle,
			Message:  msgStorm,
		})
	}
	if isHeavyRain(s.NowCode) || isHeavyRain(s.SoonCode) {
		alerts = append(alerts, Alert{
			Kind:     KindHeavyRain,
			Severity: SeverityWarning,
			Title:    alertTitle,
			Message:  msgHeavyRain,
		})
	}
	if s.NowWindKmh > p.windKmh || s.SoonWindKmh > p.windKmh {
		alerts = append(alerts, Alert{
			Kind:     KindWind,
			Severity: SeverityWarning,
			Title:    alertTitle,
			Message:  msgWind,
		})
	}
	if s.SoonPrecipMm > 0 || s.RainChance >= p.rainChancePct {
		alerts = append(alerts, Alert{
			Kind:     KindRainSoon,
			Severity: SeverityInfo,
			Title:    alertTitle,
			Message:  msgRainSoon,
		})
	}

	return alerts
}

// kindPriority menentukan peringatan mana yang dipilih kalau beberapa
// kondisi terjadi bersamaan. Angka lebih kecil = lebih diprioritaskan.
var kindPriority = map[Kind]int{
	KindStorm:     0,
	KindHeavyRain: 1,
	KindWind:      2,
	KindRainSoon:  3,
}

// pickAlert memilih satu peringatan paling penting, atau nil kalau cuaca aman.
func pickAlert(alerts []Alert) *Alert {
	if len(alerts) == 0 {
		return nil
	}
	best := alerts[0]
	for _, a := range alerts[1:] {
		if kindPriority[a.Kind] < kindPriority[best.Kind] {
			best = a
		}
	}
	return &best
}

// shouldSend menegakkan jeda antar-peringatan. Umur peringatan terakhir
// (SinceLastSeconds) sudah dihitung database, jadi tidak ada perbandingan
// waktu/zona waktu di sini.
func shouldSend(state *State) bool {
	if state == nil || state.SinceLastSeconds == nil {
		return true
	}
	return *state.SinceLastSeconds >= alertCooldown.Seconds()
}

func isStorm(code int) bool {
	return code >= 95 && code <= 99
}

func isHeavyRain(code int) bool {
	return code == 65 || code == 82
}

// weatherCodeRank memberi peringkat kode cuaca WMO supaya kode terburuk
// (badai) menang atas kode ringan saat meringkas prakiraan.
func weatherCodeRank(code int) int {
	switch {
	case code >= 95:
		return 6 // badai / petir
	case code == 65 || code == 82:
		return 5 // hujan lebat
	case code == 63 || code == 81:
		return 4 // hujan sedang
	case code == 61 || code == 80:
		return 3 // hujan ringan
	case code == 51 || code == 53 || code == 55 || code == 56 || code == 57:
		return 2 // gerimis
	case code == 45 || code == 48:
		return 1 // kabut
	default:
		return 0
	}
}
