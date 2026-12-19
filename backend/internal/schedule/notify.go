package schedule

import (
	"context"
	"fmt"
	"log"
	"strings"
	"time"
)

// Notifier mengirim satu push ke semua perangkat milik satu pengguna.
// notification.Service sudah memenuhi interface ini apa adanya.
type Notifier interface {
	NotifyUser(ctx context.Context, userID, title, body string, data map[string]string) error
}

// NotifyInfo adalah bahan untuk menyusun teks push sebuah pengajuan.
type NotifyInfo struct {
	TunanetraID   string
	CompanionName string
	Action        string
	Title         string
	RepeatType    string
	Time          string
	Day           string
	StartDate     string
}

var monthNames = [13]string{"", "Januari", "Februari", "Maret", "April", "Mei", "Juni",
	"Juli", "Agustus", "September", "Oktober", "November", "Desember"}

func speakDate(iso string) string {
	d, err := time.Parse(dateLayout, iso)
	if err != nil {
		return ""
	}
	return fmt.Sprintf("%d %s %d", d.Day(), monthNames[d.Month()], d.Year())
}

func describeRepeat(in *NotifyInfo) string {
	return repeatText(in.RepeatType, in.Day, in.StartDate)
}

// repeatText menyusun keterangan pengulangan dari nilai enum + hari/tanggal.
// Dipakai bersama oleh notifikasi ke tunanetra maupun ke pendamping supaya
// bunyinya konsisten.
func repeatText(repeatType, day, startDate string) string {
	day = strings.TrimSpace(day)
	switch repeatType {
	case RepeatDaily:
		return "setiap hari"
	case RepeatWeekly:
		if day != "" {
			return "setiap hari " + day
		}
		return "setiap minggu"
	default:
		if d := speakDate(startDate); d != "" {
			return "sekali saja pada " + d
		}
		return "sekali saja"
	}
}

// buildNotifyBody menyusun isi push sesuai aksi pendamping.
func buildNotifyBody(in *NotifyInfo) string {
	name := strings.TrimSpace(in.CompanionName)
	if name == "" {
		name = "Seorang pendamping"
	}
	title := in.Title
	if title == "" {
		title = "tanpa judul"
	}
	clock := strings.Replace(in.Time, ":", ".", 1)
	repeat := repeatPhrase(describeRepeat(in))

	switch in.Action {
	case ActionUbah:
		return fmt.Sprintf("%s ingin mengubah jadwal menjadi %s pukul %s%s.",
			name, title, clock, repeat)
	case ActionHapus:
		return fmt.Sprintf("%s ingin menghapus jadwal %s pukul %s%s.",
			name, title, clock, repeat)
	default:
		return fmt.Sprintf("%s ingin menambah jadwal %s pukul %s%s.",
			name, title, clock, repeat)
	}
}

// RespondResult membawa bahan notifikasi setelah tunanetra menjawab sebuah
// pengajuan jadwal. Dikembalikan oleh Repository.Respond supaya handler bisa
// memberi tahu pendamping pengaju — termasuk pengajuan lain yang ikut
// ditolak otomatis ketika penyetujuan sebuah penghapusan.
type RespondResult struct {
	RequestID     string
	TunanetraName string
	CompanionID   string
	Action        string
	Title         string
	Time          string
	RepeatType    string
	Day           string
	StartDate     string
	AutoRejected  []AutoRejectedItem
}

// AutoRejectedItem adalah pengajuan lain untuk jadwal yang sama yang ikut
// ditolak otomatis ketika tunanetra menyetujui penghapusan jadwal.
type AutoRejectedItem struct {
	RequestID   string
	CompanionID string
	Action      string
	Title       string
	Time        string
}

// actionLabel mengubah Action menjadi kata benda untuk kalimat notifikasi.
func actionLabel(action string) string {
	switch action {
	case ActionUbah:
		return "perubahan"
	case ActionHapus:
		return "penghapusan"
	default:
		return "penambahan"
	}
}

// clockText mengubah "HH:MM" menjadi "HH.MM" agar terdengar alami saat
// dibacakan/dibaca (mengikuti gaya notifikasi pengajuan yang sudah ada).
func clockText(t string) string {
	return strings.Replace(t, ":", ".", 1)
}

// buildRespondBody menyusun isi push jawaban untuk pendamping pengaju.
// [repeat] adalah keterangan pengulangan (mis. "setiap hari") supaya bunyinya
// konsisten dengan notifikasi pengajuan ke tunanetra.
func buildRespondBody(name, action, title, time, repeat string, accept, gone bool) string {
	name = strings.TrimSpace(name)
	if name == "" {
		name = "Tunanetra"
	}
	if title == "" {
		title = "tanpa judul"
	}
	clock := clockText(time)
	label := actionLabel(action)
	suffix := repeatPhrase(repeat)

	switch {
	case gone:
		return fmt.Sprintf("%s tidak dapat menyetujui pengajuan %s jadwal %s pukul %s%s karena jadwal sudah tidak ada, pengajuan otomatis ditolak.",
			name, label, title, clock, suffix)
	case accept:
		return fmt.Sprintf("%s menyetujui pengajuan %s jadwal %s pukul %s%s.",
			name, label, title, clock, suffix)
	default:
		return fmt.Sprintf("%s menolak pengajuan %s jadwal %s pukul %s%s.",
			name, label, title, clock, suffix)
	}
}

// repeatPhrase menyusun imbuhan ", akan diulangi setiap hari" (atau kosong
// kalau tidak ada) supaya notifikasi menyebut ulangannya secara konsisten.
func repeatPhrase(repeat string) string {
	repeat = strings.TrimSpace(repeat)
	if repeat == "" {
		return ""
	}
	return ", akan diulangi " + repeat
}

// buildAutoRejectBody menyusun isi push untuk pengajuan lain yang ikut
// ditolak otomatis saat tunanetra menyetujui penghapusan jadwal.
func buildAutoRejectBody(name, action, title, time string) string {
	name = strings.TrimSpace(name)
	if name == "" {
		name = "Tunanetra"
	}
	if title == "" {
		title = "tanpa judul"
	}
	return fmt.Sprintf("%s menghapus jadwal %s pukul %s, pengajuan %s Anda untuk jadwal ini otomatis ditolak.",
		name, title, clockText(time), actionLabel(action))
}

// notifyResponse mengirim push jawaban ke pendamping pengaju, lalu ke setiap
// pendamping yang pengajuannya ikut ditolak otomatis. Dijalankan di goroutine
// terpisah tanpa pembatalan context HTTP; kegagalan hanya dicatat.
func (h *Handler) notifyResponse(ctx context.Context, res *RespondResult, accept, gone bool) {
	if h.notifier == nil || res == nil {
		return
	}
	base := context.WithoutCancel(ctx)
	go func() {
		sendCtx, cancel := context.WithTimeout(base, 10*time.Second)
		defer cancel()

		status := "Ditolak"
		title := "Pengajuan Jadwal Ditolak"
		if accept && !gone {
			status = "Disetujui"
			title = "Pengajuan Jadwal Disetujui"
		}
		data := map[string]string{
			"type":       "schedule_response",
			"request_id": res.RequestID,
			"action":     res.Action,
			"status":     status,
		}
		if err := h.notifier.NotifyUser(sendCtx, res.CompanionID, title,
			buildRespondBody(res.TunanetraName, res.Action, res.Title, res.Time,
				repeatText(res.RepeatType, res.Day, res.StartDate), accept, gone), data); err != nil {
			log.Printf("[jadwal] gagal mengirim notifikasi jawaban ke %s: %v", res.CompanionID, err)
		}

		for _, s := range res.AutoRejected {
			d := map[string]string{
				"type":       "schedule_response",
				"request_id": s.RequestID,
				"action":     s.Action,
				"status":     "Ditolak",
			}
			if err := h.notifier.NotifyUser(sendCtx, s.CompanionID, "Pengajuan Jadwal Ditolak",
				buildAutoRejectBody(res.TunanetraName, s.Action, s.Title, s.Time), d); err != nil {
				log.Printf("[jadwal] gagal mengirim notifikasi tolak-otomatis ke %s: %v", s.CompanionID, err)
			}
		}
	}()
}

// notifyNewRequest mengirim push di goroutine terpisah, tanpa pembatalan
// dari context HTTP. Kegagalan hanya dicatat: pengajuan sudah tersimpan.
func (h *Handler) notifyNewRequest(ctx context.Context, requestID string) {
	if h.notifier == nil {
		return
	}
	base := context.WithoutCancel(ctx)
	go func() {
		sendCtx, cancel := context.WithTimeout(base, 10*time.Second)
		defer cancel()

		info, err := h.repo.NotifyInfo(sendCtx, requestID)
		if err != nil {
			log.Printf("[jadwal] gagal menyusun notifikasi %s: %v", requestID, err)
			return
		}
		data := map[string]string{
			"type":       "schedule_request",
			"request_id": requestID,
		}
		if err := h.notifier.NotifyUser(sendCtx, info.TunanetraID,
			"Pengajuan Jadwal Baru", buildNotifyBody(info), data); err != nil {
			log.Printf("[jadwal] gagal mengirim notifikasi ke %s: %v", info.TunanetraID, err)
		}
	}()
}

// buildOwnBody menyusun isi push perubahan jadwal mandiri untuk pendamping.
// Dipakai saat tunanetra menambah, mengubah, atau menghapus jadwal sendiri.
func buildOwnBody(name, action, title, time, repeat string) string {
	name = strings.TrimSpace(name)
	if name == "" {
		name = "Tunanetra"
	}
	clock := clockText(time)
	suffix := repeatPhrase(repeat)

	at := ""
	if clock != "" {
		at = " pukul " + clock
	}

	switch action {
	case ActionUbah:
		return fmt.Sprintf("%s mengubah jadwal menjadi %s%s%s.", name, title, at, suffix)
	case ActionHapus:
		if title == "" {
			return fmt.Sprintf("%s menghapus sebuah jadwal%s%s.", name, at, suffix)
		}
		return fmt.Sprintf("%s menghapus jadwal %s%s%s.", name, title, at, suffix)
	default:
		return fmt.Sprintf("%s menambah jadwal %s%s%s.", name, title, at, suffix)
	}
}

// notifyOwnChanged memberi tahu semua pendamping terhubung bahwa tunanetra
// menambah/mengubah/menghapus jadwal mandirinya. Dijalankan di goroutine
// terpisah tanpa pembatalan dari context HTTP; kegagalan hanya dicatat.
func (h *Handler) notifyOwnChanged(ctx context.Context, tunanetraID, action, title, clockTime, repeatType, day, startDate string) {
	if h.notifier == nil {
		return
	}
	base := context.WithoutCancel(ctx)
	go func() {
		sendCtx, cancel := context.WithTimeout(base, 10*time.Second)
		defer cancel()

		companions, err := h.repo.ListConnectedCompanions(sendCtx, tunanetraID)
		if err != nil {
			log.Printf("[jadwal] gagal mengambil pendamping terhubung %s: %v", tunanetraID, err)
			return
		}
		if len(companions) == 0 {
			return
		}

		name, err := h.repo.TunanetraName(sendCtx, tunanetraID)
		if err != nil {
			log.Printf("[jadwal] gagal mengambil nama tunanetra %s: %v", tunanetraID, err)
			return
		}

		body := buildOwnBody(name, action, title, clockTime, repeatText(repeatType, day, startDate))
		data := map[string]string{
			"type":   "schedule_own_changed",
			"action": action,
		}
		for _, cid := range companions {
			if err := h.notifier.NotifyUser(sendCtx, cid, "Jadwal Tunanetra", body, data); err != nil {
				log.Printf("[jadwal] gagal mengirim notifikasi jadwal ke %s: %v", cid, err)
			}
		}
	}()
}
