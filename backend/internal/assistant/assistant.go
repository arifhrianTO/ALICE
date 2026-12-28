package assistant

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"alice-backend/internal/schedule"
)

type AskRequest struct {
	Question              string   `json:"question"`
	Latitude              *float64 `json:"latitude"`
	Longitude             *float64 `json:"longitude"`
	LocationName          string   `json:"locationName"`
	Timezone              string   `json:"timezone"`
	TimezoneOffsetMinutes int      `json:"timezoneOffsetMinutes"`
	BatteryLevel          *int     `json:"batteryLevel"`

	// UserID diisi oleh handler dari sesi login, bukan dari badan permintaan.
	// Dipakai untuk mengambil jadwal milik pengguna yang sedang bertanya.
	UserID string `json:"-"`
}

type Answer struct {
	Answer string `json:"answer"`
	Intent string `json:"intent"`
}

// ScheduleReader adalah cara Handler membaca jadwal milik seorang pengguna.
// Kontrak ini dipenuhi apa adanya oleh schedule.Repository. Dibuat sebagai
// interface supaya pengujian tidak perlu database.
type ScheduleReader interface {
	ListSchedules(ctx context.Context, userID, tunanetraID string) ([]schedule.Schedule, error)
}

type Handler struct {
	client    *http.Client
	schedules ScheduleReader // boleh nil; fitur jadwal dimatikan
}

func NewHandler(schedules ScheduleReader) *Handler {
	return &Handler{
		client:    &http.Client{Timeout: 8 * time.Second},
		schedules: schedules,
	}
}

var (
	dayNames   = []string{"Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"}
	monthNames = []string{"Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"}
)

const numberPattern = `(\d+|dua\s+belas|sebelas|sepuluh|sembilan|delapan|tujuh|enam|lima|empat|tiga|dua|satu)`

var (
	minutesFuture = regexp.MustCompile(`(?i)` + numberPattern + `\s+menit\s+(lagi|kemudian|kedepan)`)
	minutesPast   = regexp.MustCompile(`(?i)` + numberPattern + `\s+menit\s+(yang\s+)?(lalu|sebelum)`)
	hoursFuture   = regexp.MustCompile(`(?i)` + numberPattern + `\s+jam\s+(lagi|kemudian|kedepan)`)
	hoursPast     = regexp.MustCompile(`(?i)` + numberPattern + `\s+jam\s+(yang\s+)?(lalu|sebelum)`)
	daysFuture    = regexp.MustCompile(`(?i)` + numberPattern + `\s+hari\s+(lagi|kemudian|kedepan)`)
	daysPast      = regexp.MustCompile(`(?i)` + numberPattern + `\s+hari\s+(yang\s+)?(lalu|sebelum)`)
)

var numberWords = map[string]int{
	"satu": 1, "dua": 2, "tiga": 3, "empat": 4, "lima": 5, "enam": 6,
	"tujuh": 7, "delapan": 8, "sembilan": 9, "sepuluh": 10, "sebelas": 11, "dua belas": 12,
}

func (h *Handler) Ask(ctx context.Context, req AskRequest) (Answer, error) {
	question := normalize(req.Question)
	if question == "" {
		return Answer{}, errors.New("pertanyaan tidak boleh kosong")
	}

	loc := requestLocation(req)
	now := time.Now().In(loc)

	// Kata kunci "ringkasan" menggabungkan seluruh informasi penting
	// (waktu, tanggal, lokasi, cuaca, baterai, dan jadwal) dalam satu jawaban.
	if isSummaryQuestion(question) {
		return h.summaryAnswer(ctx, req, now), nil
	}

	// Pertanyaan jadwal dicek lebih dulu daripada aturan waktu/tanggal relatif,
	// supaya "jadwal saya besok" tidak dijawab sebagai info tanggal.
	if answer, ok := h.scheduleAnswer(ctx, question, req.UserID, now); ok {
		return answer, nil
	}

	if answer, ok := relativeTimeAnswer(question, now); ok {
		return Answer{Answer: answer, Intent: "time_relative"}, nil
	}
	if answer, ok := relativeDateAnswer(question, now); ok {
		return Answer{Answer: answer, Intent: "date_relative"}, nil
	}

	switch {
	case hasAny(question, "cuaca", "hujan", "suhu", "prakiraan", "cerah", "berawan"):
		if req.Latitude == nil || req.Longitude == nil || *req.Latitude < -90 || *req.Latitude > 90 || *req.Longitude < -180 || *req.Longitude > 180 {
			return Answer{Answer: "Untuk mengecek cuaca, ALICE memerlukan izin lokasi perangkat Anda.", Intent: "weather"}, nil
		}
		from, to := parseWeatherRange(question)
		answer, err := h.weather(ctx, *req.Latitude, *req.Longitude, from, to, now)
		return Answer{Answer: answer, Intent: "weather"}, err
	case isLocationQuestion(question):
		name := strings.TrimSpace(req.LocationName)
		if name != "" {
			return Answer{Answer: fmt.Sprintf("Anda berada di %s.", name), Intent: "location"}, nil
		}
		if req.Latitude != nil && req.Longitude != nil && *req.Latitude >= -90 && *req.Latitude <= 90 && *req.Longitude >= -180 && *req.Longitude <= 180 {
			return Answer{Answer: fmt.Sprintf("Anda berada di sekitar koordinat %.4f, %.4f.", *req.Latitude, *req.Longitude), Intent: "location"}, nil
		}
		return Answer{Answer: "Untuk mengetahui lokasi Anda, ALICE memerlukan izin lokasi perangkat.", Intent: "location"}, nil
	case hasAny(question, "baterai", "daya", "batre", "persen batrai", "persen baterai", "baterai habis", "baterai lemah"):
		if req.BatteryLevel == nil {
			return Answer{Answer: "Untuk mengetahui baterai, ALICE akan membaca perangkat Anda. Coba tanyakan lagi sebentar lagi.", Intent: "battery"}, nil
		}
		battery := *req.BatteryLevel
		msg := fmt.Sprintf("Baterai Anda saat ini %d persen.", battery)
		if battery < 20 {
			msg += " Segera isi daya ya."
		}
		return Answer{Answer: msg, Intent: "battery"}, nil
	case hasAny(question, "jam berapa", "pukul berapa", "waktu sekarang", "sekarang jam", "jam sekarang"):
		return Answer{Answer: fmt.Sprintf("Sekarang pukul %s.", now.Format("15.04")), Intent: "time"}, nil
	case hasAny(question, "tanggal berapa", "hari apa", "tanggal hari ini", "hari ini tanggal", "tanggal sekarang"):
		return Answer{Answer: fmt.Sprintf("Hari %s, %d %s %d.", dayNames[now.Weekday()], now.Day(), monthNames[now.Month()-1], now.Year()), Intent: "date"}, nil
	case hasAny(question, "halo", "hai", "selamat pagi", "selamat siang", "selamat sore", "selamat malam"):
		return Answer{Answer: "Halo, saya ALICE. Ada yang bisa saya bantu?", Intent: "greeting"}, nil
	case hasAny(question, "siapa kamu", "kamu siapa", "apa itu alice", "nama kamu"):
		return Answer{Answer: "Saya ALICE, asisten suara yang siap membantu Anda.", Intent: "identity"}, nil
	case hasAny(question, "terima kasih", "makasih", "terimakasih"):
		return Answer{Answer: "Sama-sama. Senang bisa membantu Anda.", Intent: "thanks"}, nil
	case hasAny(question, "ulangi", "katakan lagi", "tidak dengar", "tidak terdengar"):
		return Answer{Answer: "Tentu. Silakan tanyakan kembali hal yang ingin Anda ketahui.", Intent: "repeat"}, nil
	case hasAny(question, "bantuan", "bisa apa", "bisa membantu", "cara menggunakan"):
		return Answer{Answer: "Anda bisa bertanya tentang waktu, tanggal, cuaca (termasuk beberapa hari ke depan), lokasi, baterai perangkat, dan jadwal Anda. Ucapkan ringkasan untuk mendapatkan semua informasi tersebut sekaligus. Untuk jadwal, ucapkan misalnya: apa saja jadwal saya, jadwal saya hari ini, atau detail jadwal diikuti nama jadwalnya.", Intent: "help"}, nil
	default:
		return Answer{Answer: "Maaf, saya belum memahami pertanyaan itu. Saya bisa membantu soal waktu, tanggal, cuaca, lokasi, baterai, dan jadwal Anda. Ucapkan ringkasan untuk mendapatkan semua informasi sekaligus. Untuk jadwal, coba ucapkan: apa saja jadwal saya, jadwal saya hari ini, atau detail jadwal diikuti nama jadwalnya. Ucapkan bantuan untuk keterangan lengkap.", Intent: "fallback"}, nil
	}
}

func relativeTimeAnswer(question string, now time.Time) (string, bool) {
	if m := minutesFuture.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok {
			return relativeClockAnswer(now, time.Duration(n)*time.Minute, fmt.Sprintf("%d menit lagi", n)), true
		}
	}
	if m := minutesPast.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok {
			return relativeClockAnswer(now, -time.Duration(n)*time.Minute, fmt.Sprintf("%d menit yang lalu", n)), true
		}
	}
	if m := hoursFuture.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok {
			return relativeClockAnswer(now, time.Duration(n)*time.Hour, fmt.Sprintf("%d jam lagi", n)), true
		}
	}
	if m := hoursPast.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok {
			return relativeClockAnswer(now, -time.Duration(n)*time.Hour, fmt.Sprintf("%d jam yang lalu", n)), true
		}
	}

	past := hasAny(question, "yang lalu", "lalu", "sebelum")
	switch {
	case strings.Contains(question, "setengah jam"):
		if past {
			return relativeClockAnswer(now, -30*time.Minute, "30 menit yang lalu"), true
		}
		return relativeClockAnswer(now, 30*time.Minute, "30 menit lagi"), true
	case strings.Contains(question, "seperempat jam"):
		if past {
			return relativeClockAnswer(now, -15*time.Minute, "15 menit yang lalu"), true
		}
		return relativeClockAnswer(now, 15*time.Minute, "15 menit lagi"), true
	case strings.Contains(question, "sejam") || strings.Contains(question, "satu jam"):
		if past {
			return relativeClockAnswer(now, -time.Hour, "1 jam yang lalu"), true
		}
		return relativeClockAnswer(now, time.Hour, "1 jam lagi"), true
	}
	return "", false
}

func relativeClockAnswer(now time.Time, delta time.Duration, label string) string {
	target := now.Add(delta)
	return fmt.Sprintf("Sekarang pukul %s. %s pukul %s.", now.Format("15.04"), label, target.Format("15.04"))
}

func relativeDateAnswer(question string, now time.Time) (string, bool) {
	switch {
	case hasAny(question, "kemarin lusa", "kemarin dulu"):
		return relativeDayAnswer(now, -2, "Kemarin lusa"), true
	case strings.Contains(question, "besok lusa"):
		return relativeDayAnswer(now, 2, "Besok lusa"), true
	}
	if m := daysFuture.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok && n > 0 {
			return relativeDayAnswer(now, n, fmt.Sprintf("%d hari lagi", n)), true
		}
	}
	if m := daysPast.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok {
			return relativeDayAnswer(now, -n, fmt.Sprintf("%d hari yang lalu", n)), true
		}
	}
	switch {
	case strings.Contains(question, "lusa"):
		return relativeDayAnswer(now, 2, "Lusa"), true
	case strings.Contains(question, "besok"):
		return relativeDayAnswer(now, 1, "Besok"), true
	case strings.Contains(question, "kemarin"):
		return relativeDayAnswer(now, -1, "Kemarin"), true
	}
	return "", false
}

func relativeDayAnswer(now time.Time, days int, label string) string {
	target := now.AddDate(0, 0, days)
	return fmt.Sprintf("%s adalah hari %s, %d %s %d.", label, dayNames[target.Weekday()], target.Day(), monthNames[target.Month()-1], target.Year())
}

func parseNumberWord(s string) (int, bool) {
	s = strings.Join(strings.Fields(strings.ToLower(s)), " ")
	if n, err := strconv.Atoi(s); err == nil && n >= 0 {
		return n, true
	}
	n, ok := numberWords[s]
	return n, ok
}

func isLocationQuestion(question string) bool {
	return hasAny(question, "dimana", "di mana", "lokasi saya", "posisi saya")
}

func isSummaryQuestion(question string) bool {
	return hasAny(question, "ringkasan", "rangkuman", "semua informasi", "info lengkap")
}

func (h *Handler) summaryAnswer(ctx context.Context, req AskRequest, now time.Time) Answer {
	parts := []string{
		fmt.Sprintf(
			"Ringkasan hari ini. Sekarang pukul %s, hari %s, %d %s %d.",
			now.Format("15.04"),
			dayNames[now.Weekday()],
			now.Day(),
			monthNames[now.Month()-1],
			now.Year(),
		),
	}

	hasCoords := req.Latitude != nil && req.Longitude != nil &&
		*req.Latitude >= -90 && *req.Latitude <= 90 &&
		*req.Longitude >= -180 && *req.Longitude <= 180

	if name := strings.TrimSpace(req.LocationName); name != "" {
		parts = append(parts, fmt.Sprintf("Anda berada di %s.", name))
	} else if hasCoords {
		parts = append(parts, fmt.Sprintf("Anda berada di sekitar koordinat %.4f, %.4f.", *req.Latitude, *req.Longitude))
	} else {
		parts = append(parts, "Lokasi Anda belum tersedia.")
	}

	if hasCoords {
		if weatherText, err := h.weather(ctx, *req.Latitude, *req.Longitude, 0, 0, now); err == nil {
			parts = append(parts, weatherText)
		} else {
			parts = append(parts, "Informasi cuaca belum dapat diambil saat ini.")
		}
	} else {
		parts = append(parts, "Cuaca belum dapat dicek karena lokasi belum tersedia.")
	}

	if req.BatteryLevel != nil {
		battery := *req.BatteryLevel
		msg := fmt.Sprintf("Baterai Anda saat ini %d persen.", battery)
		if battery < 20 {
			msg += " Segera isi daya ya."
		}
		parts = append(parts, msg)
	} else {
		parts = append(parts, "Informasi baterai belum tersedia.")
	}

	if h.schedules == nil || req.UserID == "" {
		parts = append(parts, "Jadwal Anda belum dapat diakses saat ini.")
	} else if items, err := h.schedules.ListSchedules(ctx, req.UserID, req.UserID); err != nil {
		parts = append(parts, "Jadwal Anda belum dapat diakses saat ini.")
	} else {
		schedulePart := todayScheduleAnswer(items, now)
		if len(items) > 0 && strings.HasPrefix(schedulePart, "Hari ini Anda tidak memiliki jadwal.") {
			schedulePart = fmt.Sprintf("Hari ini Anda tidak memiliki jadwal. Total Anda memiliki %d jadwal tersimpan.", len(items))
		}
		parts = append(parts, schedulePart)
	}

	return Answer{
		Answer: strings.Join(parts, " "),
		Intent: "summary",
	}
}

func requestLocation(req AskRequest) *time.Location {
	if req.Timezone != "" {
		if loc, err := time.LoadLocation(req.Timezone); err == nil {
			return loc
		}
	}
	if req.TimezoneOffsetMinutes >= -14*60 && req.TimezoneOffsetMinutes <= 14*60 {
		return time.FixedZone("waktu perangkat", req.TimezoneOffsetMinutes*60)
	}
	return time.Local
}

// dailyForecast menampung prakiraan harian dari open-meteo. Setiap slice
// diindeks dari hari ini: [0] = hari ini, [1] = besok, dst.
type dailyForecast struct {
	MaxTemp    []float64 `json:"temperature_2m_max"`
	MinTemp    []float64 `json:"temperature_2m_min"`
	RainChance []int     `json:"precipitation_probability_max"`
	Code       []int     `json:"weather_code"`
}

func (h *Handler) weather(ctx context.Context, latitude, longitude float64, from, to int, now time.Time) (string, error) {
	params := url.Values{}
	params.Set("latitude", fmt.Sprintf("%.6f", latitude))
	params.Set("longitude", fmt.Sprintf("%.6f", longitude))
	params.Set("current", "temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code")
	params.Set("daily", "temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code")
	params.Set("forecast_days", "7")
	params.Set("timezone", "auto")
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://api.open-meteo.com/v1/forecast?"+params.Encode(), nil)
	if err != nil {
		return "", err
	}
	response, err := h.client.Do(request)
	if err != nil {
		return "", fmt.Errorf("tidak dapat mengambil prakiraan cuaca: %w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return "", fmt.Errorf("layanan cuaca merespons HTTP %d", response.StatusCode)
	}
	var data struct {
		Current struct {
			Temperature float64 `json:"temperature_2m"`
			FeelsLike   float64 `json:"apparent_temperature"`
			Humidity    int     `json:"relative_humidity_2m"`
			Code        int     `json:"weather_code"`
		} `json:"current"`
		Daily dailyForecast `json:"daily"`
	}
	if err := json.NewDecoder(response.Body).Decode(&data); err != nil {
		return "", fmt.Errorf("gagal membaca prakiraan cuaca: %w", err)
	}

	// Hanya hari ini: jawaban ringkas dengan kondisi terkini.
	if from == 0 && to == 0 {
		condition := weatherDescription(data.Current.Code)
		answer := fmt.Sprintf("Cuaca saat ini %s dengan suhu %.0f derajat Celsius. Terasa seperti %.0f derajat, kelembapan %d persen.", condition, data.Current.Temperature, data.Current.FeelsLike, data.Current.Humidity)
		if len(data.Daily.RainChance) > 0 {
			answer += fmt.Sprintf(" Peluang hujan hari ini hingga %d persen.", data.Daily.RainChance[0])
		}
		return answer, nil
	}
	return formatForecast(data.Daily, from, to, now), nil
}

// reDaysAhead menangkap "N hari ke depan", "N hari kedepan", "N hari lagi",
// atau "N hari kemudian".
var daysAheadPattern = regexp.MustCompile(`(?i)` + numberPattern + `\s+hari\s+(ke\s+depan|kedepan|lagi|kemudian)`)

// parseWeatherRange menentukan rentang hari yang diminta dalam pertanyaan
// cuaca. Nilai balik (from, to) adalah indeks harian: 0 = hari ini,
// 1 = besok, 2 = lusa. Tanpa kata "hari", hanya hari ini (0,0).
func parseWeatherRange(question string) (from, to int) {
	if strings.Contains(question, "besok lusa") {
		return 2, 2
	}
	if strings.Contains(question, "lusa") {
		return 2, 2
	}
	if strings.Contains(question, "besok") || strings.Contains(question, "esok") {
		return 1, 1
	}
	if hasAny(question, "hari ini", "sekarang") {
		return 0, 0
	}
	if m := daysAheadPattern.FindStringSubmatch(question); m != nil {
		if n, ok := parseNumberWord(m[1]); ok && n > 0 {
			return 0, clampForecastDays(n)
		}
	}
	if hasAny(question, "berapa hari", "beberapa hari") {
		return 0, 3
	}
	return 0, 0
}

func clampForecastDays(n int) int {
	if n < 1 {
		return 1
	}
	if n > 6 {
		return 6
	}
	return n
}

func dayLabel(days int) string {
	switch days {
	case 0:
		return "Hari ini"
	case 1:
		return "Besok"
	case 2:
		return "Lusa"
	default:
		return fmt.Sprintf("%d hari lagi", days)
	}
}

// formatForecast merangkai ringkasan cuaca untuk hari dari..sampai (indeks
// harian dari [f], dihitung dari sekarang [now]). Indeks di luar data yang
// tersedia dilewati dengan aman.
func formatForecast(f dailyForecast, from, to int, now time.Time) string {
	if to < from {
		to = from
	}
	if to > 6 {
		to = 6
	}
	var b strings.Builder
	for i := from; i <= to; i++ {
		date := now.AddDate(0, 0, i)
		if i > from {
			b.WriteString(" ")
		}
		b.WriteString(fmt.Sprintf("%s (hari %s, %d %s): ", dayLabel(i), dayNames[date.Weekday()], date.Day(), monthNames[date.Month()-1]))
		if i < len(f.MinTemp) && i < len(f.MaxTemp) {
			b.WriteString(fmt.Sprintf("suhu %.0f sampai %.0f derajat", f.MinTemp[i], f.MaxTemp[i]))
		} else {
			b.WriteString("suhu belum diketahui")
		}
		if i < len(f.Code) {
			b.WriteString(", " + weatherDescription(f.Code[i]))
		}
		if i < len(f.RainChance) && f.RainChance[i] > 0 {
			b.WriteString(fmt.Sprintf(", peluang hujan %d persen", f.RainChance[i]))
		}
		b.WriteString(".")
	}
	return b.String()
}

func weatherDescription(code int) string {
	switch code {
	case 0:
		return "cerah"
	case 1, 2:
		return "cerah berawan"
	case 3:
		return "berawan"
	case 45, 48:
		return "berkabut"
	case 51, 53, 55, 56, 57:
		return "gerimis"
	case 61, 63, 65, 66, 67:
		return "hujan"
	case 71, 73, 75, 77:
		return "bersalju"
	case 80, 81, 82:
		return "hujan lebat"
	case 85, 86:
		return "hujan salju"
	case 95, 96, 99:
		return "hujan badai"
	default:
		return "belum diketahui"
	}
}

func normalize(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	return strings.Join(strings.Fields(strings.Map(func(r rune) rune {
		if r == '?' || r == '!' || r == '.' || r == ',' {
			return ' '
		}
		return r
	}, s)), " ")
}

func hasAny(text string, phrases ...string) bool {
	for _, phrase := range phrases {
		if text == phrase || strings.Contains(text, phrase) {
			return true
		}
	}
	return false
}

// ---------------------------------------------------------------------
// Jadwal
// ---------------------------------------------------------------------

// scheduleAnswer menangani pertanyaan seputar jadwal. Nilai balik kedua
// false berarti pertanyaan ini bukan soal jadwal, sehingga pemanggil
// meneruskannya ke aturan lain.
//
// Tiga bentuk pertanyaan yang dikenali:
//   - "detail jadwal <nama>"   -> detail satu jadwal
//   - "jadwal ... hari ini"    -> nama jadwal hari ini saja
//   - sisanya (mis. "apa saja jadwal saya") -> nama semua jadwal
func (h *Handler) scheduleAnswer(ctx context.Context, question, userID string, now time.Time) (Answer, bool) {
	if !strings.Contains(question, "jadwal") {
		return Answer{}, false
	}

	// Pertanyaan jelas soal jadwal, tetapi datanya belum bisa diambil.
	if h.schedules == nil || userID == "" {
		return Answer{Answer: "Maaf, ALICE belum bisa mengakses jadwal Anda saat ini. Coba lagi sebentar lagi ya.", Intent: "schedule"}, true
	}

	items, err := h.schedules.ListSchedules(ctx, userID, userID)
	if err != nil {
		return Answer{Answer: "Maaf, ALICE tidak dapat mengakses jadwal Anda saat ini.", Intent: "schedule"}, true
	}

	if strings.Contains(question, "detail") {
		name := scheduleNameFromQuestion(question)
		return Answer{Answer: detailScheduleAnswer(items, name), Intent: "schedule_detail"}, true
	}

	if hasAny(question, "hari ini", "sekarang", "hari ini apa") {
		return Answer{Answer: todayScheduleAnswer(items, now), Intent: "schedule_today"}, true
	}

	return Answer{Answer: allScheduleAnswer(items), Intent: "schedule_all"}, true
}

// allScheduleAnswer menyebutkan NAMA semua jadwal saja.
func allScheduleAnswer(items []schedule.Schedule) string {
	if len(items) == 0 {
		return "Anda belum memiliki jadwal."
	}
	return fmt.Sprintf("Anda memiliki %d jadwal: %s.", len(items), strings.Join(scheduleTitles(items), ", "))
}

// todayScheduleAnswer menyebutkan NAMA jadwal yang berlangsung hari ini saja.
func todayScheduleAnswer(items []schedule.Schedule, now time.Time) string {
	var names []string
	for _, s := range items {
		if scheduleOccursOn(s, now) {
			names = append(names, s.Title)
		}
	}
	if len(names) == 0 {
		return "Hari ini Anda tidak memiliki jadwal."
	}
	return fmt.Sprintf("Hari ini Anda memiliki %d jadwal: %s.", len(names), strings.Join(names, ", "))
}

// detailScheduleAnswer menyebutkan detail satu jadwal yang dicari berdasarkan
// namanya. Kalau tidak ada atau terlalu banyak yang cocok, ALICE menjelaskan.
func detailScheduleAnswer(items []schedule.Schedule, name string) string {
	if len(items) == 0 {
		return "Anda belum memiliki jadwal."
	}
	name = strings.TrimSpace(name)
	if name == "" {
		return "Jadwal mana yang ingin Anda ketahui detailnya? Anda memiliki: " + strings.Join(scheduleTitles(items), ", ") + "."
	}

	matches := matchSchedules(items, name)
	switch len(matches) {
	case 0:
		return fmt.Sprintf("Maaf, ALICE tidak menemukan jadwal bernama %s. Jadwal Anda: %s.", name, strings.Join(scheduleTitles(items), ", "))
	case 1:
		return describeSchedule(matches[0])
	default:
		return "Ada beberapa jadwal yang cocok: " + strings.Join(scheduleTitles(matches), ", ") + ". Sebutkan nama jadwalnya lebih lengkap ya."
	}
}

func describeSchedule(s schedule.Schedule) string {
	var b strings.Builder
	b.WriteString("Jadwal ")
	b.WriteString(s.Title)
	if s.Time != "" {
		b.WriteString(", pukul " + strings.Replace(s.Time, ":", ".", 1))
	}
	if desc := repeatDescription(s); desc != "" {
		b.WriteString(", " + desc)
	}
	if s.ReminderMinutes > 0 {
		b.WriteString(fmt.Sprintf(", pengingat %d menit sebelum jadwal dimulai", s.ReminderMinutes))
	}
	b.WriteString(".")
	return b.String()
}

func repeatDescription(s schedule.Schedule) string {
	switch s.RepeatType {
	case schedule.RepeatDaily:
		return "setiap hari"
	case schedule.RepeatWeekly:
		if s.Day != nil && strings.TrimSpace(*s.Day) != "" {
			return "setiap hari " + strings.TrimSpace(*s.Day)
		}
		return "setiap minggu"
	default:
		if d, ok := parseDate(s.StartDate); ok {
			return fmt.Sprintf("sekali saja pada %d %s %d", d.Day(), monthNames[d.Month()-1], d.Year())
		}
		return "sekali saja"
	}
}

// scheduleOccursOn memeriksa apakah jadwal berlangsung pada tanggal tertentu.
// Mengikuti aturan yang sama dengan halaman jadwal di aplikasi.
func scheduleOccursOn(s schedule.Schedule, day time.Time) bool {
	today := ymd(day)

	start, hasStart := parseDate(s.StartDate)
	if hasStart {
		start = ymd(start)
		if today.Before(start) {
			return false
		}
	}

	switch s.RepeatType {
	case schedule.RepeatDaily:
		return true
	case schedule.RepeatWeekly:
		if s.Day != nil && strings.TrimSpace(*s.Day) == dayNames[day.Weekday()] {
			return true
		}
		if hasStart {
			return start.Weekday() == day.Weekday()
		}
		return false
	default: // Tidak berulang
		return hasStart && today.Equal(start)
	}
}

// matchSchedules mencocokkan nama ucapan ke judul jadwal: cocok persis dulu,
// lalu sebagian, lalu berdasarkan kata.
func matchSchedules(items []schedule.Schedule, name string) []schedule.Schedule {
	n := normalize(name)
	if n == "" {
		return nil
	}

	var exact []schedule.Schedule
	for _, s := range items {
		if normalize(s.Title) == n {
			exact = append(exact, s)
		}
	}
	if len(exact) > 0 {
		return exact
	}

	var partial []schedule.Schedule
	for _, s := range items {
		title := normalize(s.Title)
		if title == "" {
			continue
		}
		if strings.Contains(title, n) || strings.Contains(n, title) {
			partial = append(partial, s)
		}
	}
	if len(partial) > 0 {
		return partial
	}

	tokens := strings.Fields(n)
	var byWords []schedule.Schedule
	for _, s := range items {
		title := normalize(s.Title)
		if title == "" {
			continue
		}
		all := true
		for _, t := range tokens {
			if !strings.Contains(title, t) {
				all = false
				break
			}
		}
		if all {
			byWords = append(byWords, s)
		}
	}
	return byWords
}

// scheduleNameFromQuestion mengambil nama jadwal setelah kata "jadwal",
// membuang kata pengantar seperti "saya", "yang", dan "nama".
func scheduleNameFromQuestion(question string) string {
	idx := strings.Index(question, "jadwal")
	if idx < 0 {
		return ""
	}
	rest := strings.TrimSpace(question[idx+len("jadwal"):])

	fillers := []string{"saya", "aku", "ku", "yang", "untuk", "adalah", "nama", "namanya", "dari", "itu", "ini", "jadwal"}
	for changed := true; changed; {
		changed = false
		for _, f := range fillers {
			if rest == f {
				rest = ""
				changed = true
				break
			}
			if strings.HasPrefix(rest, f+" ") {
				rest = strings.TrimSpace(rest[len(f)+1:])
				changed = true
				break
			}
		}
	}
	return strings.TrimSpace(rest)
}

func scheduleTitles(items []schedule.Schedule) []string {
	names := make([]string, 0, len(items))
	for _, s := range items {
		names = append(names, s.Title)
	}
	return names
}

func parseDate(iso *string) (time.Time, bool) {
	if iso == nil || strings.TrimSpace(*iso) == "" {
		return time.Time{}, false
	}
	d, err := time.Parse("2006-01-02", strings.TrimSpace(*iso))
	if err != nil {
		return time.Time{}, false
	}
	return d, true
}

// ymd memotong waktu menjadi tanggal saja (tengah malam UTC) supaya dua
// tanggal bisa dibandingkan tanpa terpengaruh zona waktu.
func ymd(t time.Time) time.Time {
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, time.UTC)
}
