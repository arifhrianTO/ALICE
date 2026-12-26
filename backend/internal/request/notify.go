package request

import (
	"context"
	"fmt"
	"log"
	"strings"
	"time"
)

// notifyResponse memberi tahu pendamping bahwa pengajuan tautannya sudah
// dijawab tunanetra (diterima atau ditolak).
//
// Dijalankan di goroutine terpisah dengan context TANPA pembatalan, sama
// seperti notifyNewRequest: balasan ke tunanetra tidak ikut menunggu FCM,
// dan pengiriman tetap jalan walau handler sudah selesai membalas. Kegagalan
// hanya dicatat ke log.
func (s *Service) notifyResponse(ctx context.Context, requestID string, accept bool) {
	if s.notifier == nil {
		return
	}

	base := context.WithoutCancel(ctx)
	go func() {
		sendCtx, cancel := context.WithTimeout(base, 10*time.Second)
		defer cancel()

		info, err := s.repo.RespondNotifyInfo(sendCtx, requestID)
		if err != nil {
			log.Printf("[permintaan] gagal menyusun notifikasi jawaban %s: %v", requestID, err)
			return
		}

		// Kolom "user".name NOT NULL, jadi nama asli tunanetra selalu ada;
		// sebutan umum hanya jaring pengaman kalau datanya kosong.
		name := strings.TrimSpace(info.TunanetraName)
		if name == "" {
			name = "Tunanetra"
		}

		judgment, title, status := "menolak", "Permintaan Tautan Ditolak", StatusDitolak
		if accept {
			judgment, title, status = "menerima", "Permintaan Tautan Diterima", StatusTerhubung
		}
		body := fmt.Sprintf("%s %s permintaan tautan Anda.", name, judgment)

		data := map[string]string{
			"type":       "connection_response",
			"request_id": requestID,
			"status":     status,
		}
		if err := s.notifier.NotifyUser(sendCtx, info.CompanionID, title, body, data); err != nil {
			log.Printf("[permintaan] gagal mengirim notifikasi jawaban ke %s: %v", info.CompanionID, err)
		}
	}()
}
