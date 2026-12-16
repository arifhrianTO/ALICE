package weather

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"time"
)

const openMeteoURL = "https://api.open-meteo.com/v1/forecast"

// minutelySlotsPerHour = jumlah slot 15-menit dalam 60 menit ke depan.
const minutelySlotsPerHour = 4

// openMeteoClient mengambil prakiraan cuaca dari Open-Meteo (gratis, tanpa
// API key). Hanya dipakai oleh Service; disimpan sebagai field supaya bisa
// diganti klien HTTP-nya saat pengujian.
type openMeteoClient struct {
	client *http.Client
}

func newOpenMeteoClient() *openMeteoClient {
	return &openMeteoClient{client: &http.Client{Timeout: 8 * time.Second}}
}

// fetchSnapshot mengambil kondisi terkini + beberapa jam ke depan untuk
// satu titik, lalu meringkasnya menjadi Snapshot.
func (c *openMeteoClient) fetchSnapshot(ctx context.Context, lat, lon float64) (Snapshot, error) {
	params := url.Values{}
	params.Set("latitude", fmt.Sprintf("%.4f", lat))
	params.Set("longitude", fmt.Sprintf("%.4f", lon))
	params.Set("current", "weather_code,wind_speed_10m,precipitation")
	params.Set("hourly", "precipitation_probability,weather_code,wind_speed_10m,precipitation")
	params.Set("minutely_15", "precipitation")
	params.Set("forecast_days", "1")
	// Tanpa dua parameter ini, array hourly/minutely_15 dimulai dari pukul
	// 00:00 hari ini (sudah lewat), bukan dari jam sekarang. forecast_hours
	// memangkas jadi N jam mulai sekarang; forecast_minutely_15 memangkas
	// jadi N slot 15-menit mulai sekarang.
	params.Set("forecast_hours", fmt.Sprintf("%d", rainLookaheadHours))
	params.Set("forecast_minutely_15", fmt.Sprintf("%d", minutelySlotsPerHour))
	params.Set("timezone", "auto")

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, openMeteoURL+"?"+params.Encode(), nil)
	if err != nil {
		return Snapshot{}, err
	}

	resp, err := c.client.Do(req)
	if err != nil {
		return Snapshot{}, fmt.Errorf("tidak dapat mengambil prakiraan cuaca: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return Snapshot{}, fmt.Errorf("layanan cuaca merespons HTTP %d", resp.StatusCode)
	}

	var data struct {
		Current struct {
			Code          int     `json:"weather_code"`
			Wind          float64 `json:"wind_speed_10m"`
			Precipitation float64 `json:"precipitation"`
		} `json:"current"`
		Hourly struct {
			PrecipitationProbability []int     `json:"precipitation_probability"`
			WeatherCode              []int     `json:"weather_code"`
			WindSpeed                []float64 `json:"wind_speed_10m"`
			Precipitation            []float64 `json:"precipitation"`
		} `json:"hourly"`
		Minutely15 struct {
			Precipitation []float64 `json:"precipitation"`
		} `json:"minutely_15"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&data); err != nil {
		return Snapshot{}, fmt.Errorf("gagal membaca prakiraan cuaca: %w", err)
	}

	snap := Snapshot{
		NowCode:     data.Current.Code,
		NowWindKmh:  data.Current.Wind,
		NowPrecipMm: data.Current.Precipitation,
	}

	// Peluang hujan, angin, dan kode cuaca terburuk dalam beberapa jam ke depan.
	for i := 0; i < len(data.Hourly.PrecipitationProbability) && i < rainLookaheadHours; i++ {
		if p := data.Hourly.PrecipitationProbability[i]; p > snap.RainChance {
			snap.RainChance = p
		}
	}
	for i := 0; i < len(data.Hourly.WindSpeed) && i < rainLookaheadHours; i++ {
		if w := data.Hourly.WindSpeed[i]; w > snap.SoonWindKmh {
			snap.SoonWindKmh = w
		}
	}
	for i := 0; i < len(data.Hourly.WeatherCode) && i < rainLookaheadHours; i++ {
		if code := data.Hourly.WeatherCode[i]; weatherCodeRank(code) > weatherCodeRank(snap.SoonCode) {
			snap.SoonCode = code
		}
	}

	// Curah hujan terbesar dalam 60 menit ke depan (4 slot x 15 menit).
	for i := 0; i < len(data.Minutely15.Precipitation) && i < minutelySlotsPerHour; i++ {
		if p := data.Minutely15.Precipitation[i]; p > snap.SoonPrecipMm {
			snap.SoonPrecipMm = p
		}
	}

	return snap, nil
}
