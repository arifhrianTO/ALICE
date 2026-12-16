// Command weathertest memicu satu peringatan cuaca secara langsung (mode uji).
//
// Contoh pemakaian dari folder backend/:
//
//	go run ./cmd/weathertest -kind rain_soon
//	go run ./cmd/weathertest -kind storm
//	go run ./cmd/weathertest -kind heavy_rain
//	go run ./cmd/weathertest -kind wind
//
// Opsi -user bisa diisi user_id tunanetra lain; default-nya akun uji
// (Firgi Wardanas, pemilik token perangkat terbaru).
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"time"

	"alice-backend/internal/notification"
	"alice-backend/internal/shared/config"
	"alice-backend/internal/shared/database"
	"alice-backend/internal/weather"
)

const defaultTestUserID = "d912a77c-9c04-467d-a275-3c02a7af1d24"

func main() {
	kindFlag := flag.String("kind", "", "jenis peringatan: rain_soon | storm | heavy_rain | wind")
	userID := flag.String("user", defaultTestUserID, "user_id tunanetra tujuan")
	flag.Parse()

	if *kindFlag == "" {
		log.Fatal("-kind wajib diisi: rain_soon | storm | heavy_rain | wind")
	}

	cfg, err := config.Load()
	if err != nil {
		log.Fatalf("konfigurasi tidak valid: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	db, err := database.Connect(ctx, cfg.DSN())
	if err != nil {
		log.Fatalf("gagal konek ke database: %v", err)
	}
	defer db.Close()

	sender, err := notification.NewFCMSender(ctx, cfg.FirebaseCredentialsFile)
	if err != nil {
		log.Fatalf("FCM tidak aktif: %v", err)
	}
	notifService := notification.NewService(notification.NewRepository(db), sender)
	weatherService := weather.NewService(weather.NewRepository(db), notifService)

	alert, err := weatherService.TriggerTestAlert(ctx, *userID, weather.Kind(*kindFlag))
	if err != nil {
		log.Fatalf("gagal mengirim peringatan uji: %v", err)
	}

	fmt.Printf("Peringatan uji terkirim ke %s\n", *userID)
	fmt.Printf("  kind    : %s\n", alert.Kind)
	fmt.Printf("  severity: %s\n", alert.Severity)
	fmt.Printf("  title   : %s\n", alert.Title)
	fmt.Printf("  message : %s\n", alert.Message)
}
