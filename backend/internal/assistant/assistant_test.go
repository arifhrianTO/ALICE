package assistant

import (
	"context"
	"strings"
	"testing"
	"time"

	"alice-backend/internal/schedule"
)

func TestAskMatchesBasicFAQ(t *testing.T) {
	handler := NewHandler(nil)
	tests := []struct {
		question string
		intent   string
	}{
		{"Halo Alice!", "greeting"},
		{"Kamu siapa?", "identity"},
		{"Tolong ulangi jawaban", "repeat"},
		{"Bagaimana cuaca hari ini?", "weather"},
	}
	for _, test := range tests {
		t.Run(test.intent, func(t *testing.T) {
			answer, err := handler.Ask(context.Background(), AskRequest{Question: test.question})
			if err != nil {
				t.Fatalf("Ask() error = %v", err)
			}
			if answer.Intent != test.intent || strings.TrimSpace(answer.Answer) == "" {
				t.Fatalf("Ask() = %+v, want intent %q and non-empty answer", answer, test.intent)
			}
		})
	}
}

func TestAskUsesDeviceTimezoneOffset(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{
		Question:              "sekarang jam berapa",
		TimezoneOffsetMinutes: -420,
	})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "time" || !strings.HasPrefix(answer.Answer, "Sekarang pukul ") {
		t.Fatalf("unexpected answer: %+v", answer)
	}
}

func TestWeatherWithoutCoordinatesRequestsLocation(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{Question: "Apakah hari ini hujan?"})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "weather" || !strings.Contains(answer.Answer, "izin lokasi") {
		t.Fatalf("unexpected answer: %+v", answer)
	}
}

func TestRelativeDateAnswers(t *testing.T) {
	now := time.Date(2026, 11, 20, 10, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	tests := []struct {
		question string
		want     string
	}{
		{"besok tanggal berapa", "Besok adalah hari Sabtu, 21 November 2026."},
		{"lusa tanggal berapa", "Lusa adalah hari Minggu, 22 November 2026."},
		{"kemarin hari apa", "Kemarin adalah hari Kamis, 19 November 2026."},
		{"kemarin lusa tanggal berapa", "Kemarin lusa adalah hari Rabu, 18 November 2026."},
		{"2 hari lagi tanggal berapa", "2 hari lagi adalah hari Minggu, 22 November 2026."},
		{"tiga hari yang lalu tanggal berapa", "3 hari yang lalu adalah hari Selasa, 17 November 2026."},
	}
	for _, test := range tests {
		t.Run(test.question, func(t *testing.T) {
			got, ok := relativeDateAnswer(normalize(test.question), now)
			if !ok || got != test.want {
				t.Fatalf("relativeDateAnswer() = %q, %v; want %q, true", got, ok, test.want)
			}
		})
	}
}

func TestRelativeTimeAnswers(t *testing.T) {
	now := time.Date(2026, 11, 20, 10, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	tests := []struct {
		question string
		want     string
	}{
		{"2 jam lagi jam berapa", "Sekarang pukul 10.00. 2 jam lagi pukul 12.00."},
		{"30 menit yang lalu jam berapa", "Sekarang pukul 10.00. 30 menit yang lalu pukul 09.30."},
		{"setengah jam lagi jam berapa", "Sekarang pukul 10.00. 30 menit lagi pukul 10.30."},
		{"sejam yang lalu jam berapa", "Sekarang pukul 10.00. 1 jam yang lalu pukul 09.00."},
	}
	for _, test := range tests {
		t.Run(test.question, func(t *testing.T) {
			got, ok := relativeTimeAnswer(normalize(test.question), now)
			if !ok || got != test.want {
				t.Fatalf("relativeTimeAnswer() = %q, %v; want %q, true", got, ok, test.want)
			}
		})
	}
}

func TestAskHandlesRelativeDates(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{Question: "besok tanggal berapa", TimezoneOffsetMinutes: 420})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "date_relative" || !strings.Contains(answer.Answer, "Besok adalah hari") {
		t.Fatalf("unexpected answer: %+v", answer)
	}
}

func TestAskLocationUseCases(t *testing.T) {
	handler := NewHandler(nil)

	named, err := handler.Ask(context.Background(), AskRequest{Question: "saya sedang dimana", LocationName: "Batam"})
	if err != nil {
		t.Fatal(err)
	}
	if named.Intent != "location" || !strings.Contains(named.Answer, "Batam") {
		t.Fatalf("unexpected named location answer: %+v", named)
	}

	latitude, longitude := 1.1301, 104.0529
	coords, err := handler.Ask(context.Background(), AskRequest{Question: "lokasi saya", Latitude: &latitude, Longitude: &longitude})
	if err != nil {
		t.Fatal(err)
	}
	if coords.Intent != "location" || !strings.Contains(coords.Answer, "koordinat") {
		t.Fatalf("unexpected coordinate answer: %+v", coords)
	}

	missing, err := handler.Ask(context.Background(), AskRequest{Question: "posisi saya"})
	if err != nil {
		t.Fatal(err)
	}
	if missing.Intent != "location" || !strings.Contains(missing.Answer, "izin lokasi") {
		t.Fatalf("unexpected missing location answer: %+v", missing)
	}
}

func TestAskLocationUsesFullNameWithoutSekitar(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{
		Question:     "saya sedang di mana",
		LocationName: "Jl. Ahmad Yani No. 12, Batu Selicin, Batam, Lubuk Baja, Kepulauan Riau",
	})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "location" {
		t.Fatalf("unexpected intent: %+v", answer)
	}
	if !strings.Contains(answer.Answer, "Anda berada di Jl. Ahmad Yani No. 12") {
		t.Fatalf("full address not in answer: %+v", answer.Answer)
	}
	if strings.Contains(answer.Answer, "sekitar") {
		t.Fatalf("answer should not contain 'sekitar': %q", answer.Answer)
	}
}

func TestAskBatteryUseCases(t *testing.T) {
	handler := NewHandler(nil)

	noData, err := handler.Ask(context.Background(), AskRequest{Question: "berapa baterai saya"})
	if err != nil {
		t.Fatal(err)
	}
	if noData.Intent != "battery" || noData.Answer == "" {
		t.Fatalf("unexpected no-data battery answer: %+v", noData)
	}

	level := 65
	healthy, err := handler.Ask(context.Background(), AskRequest{Question: "berapa dayanya", BatteryLevel: &level})
	if err != nil {
		t.Fatal(err)
	}
	if healthy.Intent != "battery" || !strings.Contains(healthy.Answer, "65 persen") {
		t.Fatalf("unexpected healthy battery answer: %+v", healthy)
	}
	if strings.Contains(healthy.Answer, "isi daya") {
		t.Fatalf("healthy battery should not suggest charging: %q", healthy.Answer)
	}

	low := 8
	weak, err := handler.Ask(context.Background(), AskRequest{Question: "baterai lemah?", BatteryLevel: &low})
	if err != nil {
		t.Fatal(err)
	}
	if weak.Intent != "battery" || !strings.Contains(weak.Answer, "8 persen") || !strings.Contains(weak.Answer, "isi daya") {
		t.Fatalf("unexpected low battery answer: %+v", weak)
	}
}

func TestParseWeatherRange(t *testing.T) {
	tests := []struct {
		question string
		wantFrom int
		wantTo   int
	}{
		{"cuaca hari ini", 0, 0},
		{"cuaca besok gimana", 1, 1},
		{"cuaca lusa", 2, 2},
		{"cuaca 3 hari ke depan", 0, 3},
		{"cuaca lima hari kedepan", 0, 5},
		{"berapa hari ke depan", 0, 3},
		{"cuaca sekarang", 0, 0},
		{"cuaca hari ini saja", 0, 0},
	}
	for _, test := range tests {
		t.Run(test.question, func(t *testing.T) {
			from, to := parseWeatherRange(normalize(test.question))
			if from != test.wantFrom || to != test.wantTo {
				t.Fatalf("parseWeatherRange(%q) = (%d, %d); want (%d, %d)", test.question, from, to, test.wantFrom, test.wantTo)
			}
		})
	}
}

func TestFormatForecast(t *testing.T) {
	now := time.Date(2026, 11, 20, 10, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	f := dailyForecast{
		MaxTemp:    []float64{31, 30},
		MinTemp:    []float64{25, 26},
		RainChance: []int{40, 60},
		Code:       []int{1, 3},
	}
	got := formatForecast(f, 0, 1, now)
	if !strings.Contains(got, "Hari ini") || !strings.Contains(got, "Besok") {
		t.Fatalf("missing day labels: %q", got)
	}
	want := "Hari ini (hari Jumat, 20 November): suhu 25 sampai 31 derajat, cerah berawan, peluang hujan 40 persen. Besok (hari Sabtu, 21 November): suhu 26 sampai 30 derajat, berawan, peluang hujan 60 persen."
	if got != want {
		t.Fatalf("formatForecast() = %q; want %q", got, want)
	}
}

// ---------------------------------------------------------------------
// Jadwal
// ---------------------------------------------------------------------

// fakeSchedules memenuhi ScheduleReader untuk pengujian tanpa database.
type fakeSchedules struct {
	items []schedule.Schedule
}

func (f fakeSchedules) ListSchedules(ctx context.Context, userID, tunanetraID string) ([]schedule.Schedule, error) {
	return f.items, nil
}

// sampleSchedules: dua jadwal harian, satu mingguan hari Rabu, dan satu
// sekali saja pada Sabtu 5 Desember 2026.
func sampleSchedules() []schedule.Schedule {
	wednesday := "Rabu"
	wednesdayStart := "2026-12-02"
	saturdayStart := "2026-12-05"

	return []schedule.Schedule{
		{ID: "1", Title: "Minum obat", RepeatType: schedule.RepeatDaily, Time: "08:00", ReminderMinutes: 10},
		{ID: "2", Title: "Senam pagi", RepeatType: schedule.RepeatDaily, Time: "06:00", ReminderMinutes: 5},
		{ID: "3", Title: "Kontrol dokter", RepeatType: schedule.RepeatWeekly, Time: "10:00", Day: &wednesday, StartDate: &wednesdayStart, ReminderMinutes: 30},
		{ID: "4", Title: "Jalan sore", RepeatType: schedule.RepeatNone, Time: "17:00", StartDate: &saturdayStart, ReminderMinutes: 0},
	}
}

func TestScheduleAllListsNamesOnly(t *testing.T) {
	got := allScheduleAnswer(sampleSchedules())
	want := "Anda memiliki 4 jadwal: Minum obat, Senam pagi, Kontrol dokter, Jalan sore."
	if got != want {
		t.Fatalf("allScheduleAnswer() = %q; want %q", got, want)
	}
}

func TestScheduleAllEmpty(t *testing.T) {
	if got := allScheduleAnswer(nil); got != "Anda belum memiliki jadwal." {
		t.Fatalf("allScheduleAnswer() = %q", got)
	}
}

func TestScheduleToday(t *testing.T) {
	// Rabu 9 Desember 2026: dua jadwal harian + jadwal mingguan hari Rabu.
	wednesday := time.Date(2026, 12, 9, 9, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	if got, want := todayScheduleAnswer(sampleSchedules(), wednesday),
		"Hari ini Anda memiliki 3 jadwal: Minum obat, Senam pagi, Kontrol dokter."; got != want {
		t.Fatalf("todayScheduleAnswer(Rabu) = %q; want %q", got, want)
	}

	// Sabtu 5 Desember 2026: dua jadwal harian + jadwal sekali saja.
	saturday := time.Date(2026, 12, 5, 9, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	if got, want := todayScheduleAnswer(sampleSchedules(), saturday),
		"Hari ini Anda memiliki 3 jadwal: Minum obat, Senam pagi, Jalan sore."; got != want {
		t.Fatalf("todayScheduleAnswer(Sabtu) = %q; want %q", got, want)
	}

	// Senin 7 Desember 2026: hanya dua jadwal harian.
	monday := time.Date(2026, 12, 7, 9, 0, 0, 0, time.FixedZone("WIB", 7*3600))
	if got, want := todayScheduleAnswer(sampleSchedules(), monday),
		"Hari ini Anda memiliki 2 jadwal: Minum obat, Senam pagi."; got != want {
		t.Fatalf("todayScheduleAnswer(Senin) = %q; want %q", got, want)
	}
}

func TestScheduleDetail(t *testing.T) {
	tests := []struct {
		name string
		want string
	}{
		{"minum obat", "Jadwal Minum obat, pukul 08.00, setiap hari, pengingat 10 menit sebelum jadwal dimulai."},
		{"kontrol dokter", "Jadwal Kontrol dokter, pukul 10.00, setiap hari Rabu, pengingat 30 menit sebelum jadwal dimulai."},
		{"jalan sore", "Jadwal Jalan sore, pukul 17.00, sekali saja pada 5 Desember 2026."},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := detailScheduleAnswer(sampleSchedules(), test.name)
			if got != test.want {
				t.Fatalf("detailScheduleAnswer(%q) = %q; want %q", test.name, got, test.want)
			}
		})
	}
}

func TestScheduleDetailNotFound(t *testing.T) {
	got := detailScheduleAnswer(sampleSchedules(), "olahraga")
	if !strings.Contains(got, "tidak menemukan") || !strings.Contains(got, "Minum obat") {
		t.Fatalf("unexpected not-found answer: %q", got)
	}
}

func TestScheduleDetailAmbiguous(t *testing.T) {
	items := []schedule.Schedule{
		{ID: "1", Title: "Minum obat pagi", RepeatType: schedule.RepeatDaily, Time: "08:00"},
		{ID: "2", Title: "Minum obat malam", RepeatType: schedule.RepeatDaily, Time: "20:00"},
	}
	got := detailScheduleAnswer(items, "minum obat")
	if !strings.Contains(got, "beberapa jadwal yang cocok") {
		t.Fatalf("unexpected ambiguous answer: %q", got)
	}
}

func TestScheduleNameFromQuestion(t *testing.T) {
	tests := map[string]string{
		"detail jadwal minum obat":              "minum obat",
		"detail jadwal saya minum obat":         "minum obat",
		"detail jadwal yang namanya senam pagi": "senam pagi",
		"detail jadwal":                         "",
	}
	for question, want := range tests {
		if got := scheduleNameFromQuestion(normalize(question)); got != want {
			t.Fatalf("scheduleNameFromQuestion(%q) = %q; want %q", question, got, want)
		}
	}
}

func TestAskScheduleIntents(t *testing.T) {
	handler := NewHandler(fakeSchedules{items: sampleSchedules()})
	tests := []struct {
		question string
		intent   string
	}{
		{"apa saja jadwal saya", "schedule_all"},
		{"daftar jadwal saya", "schedule_all"},
		{"jadwal saya hari ini apa", "schedule_today"},
		{"detail jadwal minum obat", "schedule_detail"},
	}
	for _, test := range tests {
		t.Run(test.intent, func(t *testing.T) {
			answer, err := handler.Ask(context.Background(), AskRequest{Question: test.question, UserID: "user-1"})
			if err != nil {
				t.Fatalf("Ask() error = %v", err)
			}
			if answer.Intent != test.intent || strings.TrimSpace(answer.Answer) == "" {
				t.Fatalf("Ask(%q) = %+v; want intent %q", test.question, answer, test.intent)
			}
		})
	}
}

func TestAskScheduleWithoutUser(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{Question: "apa saja jadwal saya"})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "schedule" || strings.TrimSpace(answer.Answer) == "" {
		t.Fatalf("unexpected answer: %+v", answer)
	}
}

func TestAskRingkasanCombinesAllInfo(t *testing.T) {
	handler := NewHandler(fakeSchedules{items: sampleSchedules()})
	battery := 18
	answer, err := handler.Ask(context.Background(), AskRequest{
		Question:              "ringkasan",
		UserID:                "user-1",
		LocationName:          "Batam Center",
		TimezoneOffsetMinutes: 420,
		BatteryLevel:          &battery,
	})
	if err != nil {
		t.Fatalf("Ask() error = %v", err)
	}
	if answer.Intent != "summary" {
		t.Fatalf("intent = %q, want %q", answer.Intent, "summary")
	}
	for _, want := range []string{
		"Sekarang pukul",
		"Anda berada di Batam Center",
		"Baterai Anda saat ini 18 persen. Segera isi daya ya.",
		"jadwal",
	} {
		if !strings.Contains(answer.Answer, want) {
			t.Fatalf("answer %q missing %q", answer.Answer, want)
		}
	}
}

func TestAskRingkasanWithoutOptionalContext(t *testing.T) {
	answer, err := NewHandler(nil).Ask(context.Background(), AskRequest{
		Question:              "tolong berikan ringkasan hari ini",
		TimezoneOffsetMinutes: 420,
	})
	if err != nil {
		t.Fatalf("Ask() error = %v", err)
	}
	if answer.Intent != "summary" {
		t.Fatalf("intent = %q, want %q", answer.Intent, "summary")
	}
	for _, want := range []string{
		"Sekarang pukul",
		"Lokasi Anda belum tersedia.",
		"Informasi baterai belum tersedia.",
		"Jadwal Anda belum dapat diakses saat ini.",
	} {
		if !strings.Contains(answer.Answer, want) {
			t.Fatalf("answer %q missing %q", answer.Answer, want)
		}
	}
}
