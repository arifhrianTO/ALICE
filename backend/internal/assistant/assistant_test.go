package assistant

import (
	"context"
	"strings"
	"testing"
	"time"
)

func TestAskMatchesBasicFAQ(t *testing.T) {
	handler := NewHandler()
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
	answer, err := NewHandler().Ask(context.Background(), AskRequest{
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
	answer, err := NewHandler().Ask(context.Background(), AskRequest{Question: "Apakah hari ini hujan?"})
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
	answer, err := NewHandler().Ask(context.Background(), AskRequest{Question: "besok tanggal berapa", TimezoneOffsetMinutes: 420})
	if err != nil {
		t.Fatal(err)
	}
	if answer.Intent != "date_relative" || !strings.Contains(answer.Answer, "Besok adalah hari") {
		t.Fatalf("unexpected answer: %+v", answer)
	}
}

func TestAskLocationUseCases(t *testing.T) {
	handler := NewHandler()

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
	answer, err := NewHandler().Ask(context.Background(), AskRequest{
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
	handler := NewHandler()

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
