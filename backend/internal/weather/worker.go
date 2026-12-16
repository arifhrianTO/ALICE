package weather

import (
	"context"
	"log"
	"time"
)

// Worker menjalankan pemeriksaan cuaca secara berkala.
type Worker struct {
	svc      *Service
	interval time.Duration
}

// NewWorker merakit Worker dengan interval dari konstanta checkInterval.
func NewWorker(svc *Service) *Worker {
	return &Worker{svc: svc, interval: checkInterval}
}

// Run menjalankan pemeriksaan sekali di awal, lalu tiap interval sampai
// ctx dibatalkan (mis. saat server berhenti).
func (w *Worker) Run(ctx context.Context) {
	log.Printf("[cuaca] worker peringatan dini mulai (interval %s)", w.interval)

	ticker := time.NewTicker(w.interval)
	defer ticker.Stop()

	w.svc.RunOnce(ctx)
	for {
		select {
		case <-ctx.Done():
			log.Println("[cuaca] worker peringatan dini berhenti")
			return
		case <-ticker.C:
			w.svc.RunOnce(ctx)
		}
	}
}
