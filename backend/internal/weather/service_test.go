package weather

import (
	"testing"
	"time"
)

func TestEvaluateCalm(t *testing.T) {
	snap := Snapshot{NowCode: 0, NowWindKmh: 10, RainChance: 10}
	if got := evaluate(snap, defaultParams()); len(got) != 0 {
		t.Fatalf("cuaca aman seharusnya tidak menghasilkan peringatan, dapat %v", got)
	}
}

func TestEvaluateRainSoon(t *testing.T) {
	snap := Snapshot{RainChance: rainChancePct}
	alert := pickAlert(evaluate(snap, defaultParams()))
	if alert == nil || alert.Kind != KindRainSoon {
		t.Fatalf("peluang hujan tinggi harus menghasilkan rain_soon, dapat %v", alert)
	}
}

func TestEvaluateRainSoonFromPrecipitation(t *testing.T) {
	snap := Snapshot{SoonPrecipMm: 0.4}
	alert := pickAlert(evaluate(snap, defaultParams()))
	if alert == nil || alert.Kind != KindRainSoon {
		t.Fatalf("curah hujan 60 menit ke depan harus menghasilkan rain_soon, dapat %v", alert)
	}
}

func TestEvaluateStorm(t *testing.T) {
	for _, code := range []int{95, 96, 99} {
		alert := pickAlert(evaluate(Snapshot{NowCode: code}, defaultParams()))
		if alert == nil || alert.Kind != KindStorm {
			t.Fatalf("kode %d harus menghasilkan storm, dapat %v", code, alert)
		}
	}
}

func TestEvaluateHeavyRain(t *testing.T) {
	for _, code := range []int{65, 82} {
		alert := pickAlert(evaluate(Snapshot{SoonCode: code}, defaultParams()))
		if alert == nil || alert.Kind != KindHeavyRain {
			t.Fatalf("kode %d harus menghasilkan heavy_rain, dapat %v", code, alert)
		}
	}
}

func TestEvaluateWind(t *testing.T) {
	alert := pickAlert(evaluate(Snapshot{NowWindKmh: windKmh + 1}, defaultParams()))
	if alert == nil || alert.Kind != KindWind {
		t.Fatalf("angin kencang harus menghasilkan wind, dapat %v", alert)
	}
}

func TestPickAlertPrefersStorm(t *testing.T) {
	alerts := evaluate(Snapshot{NowCode: 95, RainChance: 90}, defaultParams())
	alert := pickAlert(alerts)
	if alert == nil || alert.Kind != KindStorm {
		t.Fatalf("badai harus dipilih di atas hujan, dapat %v", alert)
	}
}

func TestShouldSend(t *testing.T) {
	if !shouldSend(nil) {
		t.Fatal("state kosong harus boleh mengirim")
	}

	recent := (1 * time.Hour).Seconds()
	if testMode {
		if !shouldSend(&State{SinceLastSeconds: &recent}) {
			t.Fatal("mode uji harus mengabaikan masa jeda")
		}
		return
	}
	if shouldSend(&State{SinceLastSeconds: &recent}) {
		t.Fatal("peringatan 1 jam lalu masih dalam masa jeda")
	}

	old := alertCooldown.Seconds()
	if !shouldSend(&State{SinceLastSeconds: &old}) {
		t.Fatal("peringatan tepat alertCooldown lalu harus boleh dikirim lagi")
	}
}

func TestWeatherCodeRank(t *testing.T) {
	if weatherCodeRank(95) <= weatherCodeRank(65) {
		t.Fatal("badai harus berperingkat lebih tinggi dari hujan lebat")
	}
	if weatherCodeRank(65) <= weatherCodeRank(0) {
		t.Fatal("hujan lebat harus berperingkat lebih tinggi dari cerah")
	}
}
