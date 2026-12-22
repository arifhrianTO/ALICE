package schedule

import (
	"context"
	"fmt"
	"log"
	"strings"
	"sync"
	"time"
)

// Jenis pengingat. Nilainya juga dipakai di kolom schedule_reminder_log.kind
// dan di data push ("kind"), jadi jangan diubah sembarangan.
const (
	ReminderBefore = "before" // sekali, di rentang reminder_minutes sebelum jam jadwal
	ReminderNow    = "now"    // tepat di jam jadwal
)

const (
	// reminderTick: seberapa sering pengecek memeriksa jadwal.
	reminderTick = 30 * time.Second
	// reminderWindow: toleransi keterlambatan untuk pengingat "now".
	reminderWindow = 2 * time.Minute
)

// ReminderStore adalah akses data untuk pengecek pengingat.
// Diimplementasikan oleh postgresRepository (SQL-nya ada di repository.go).
type ReminderStore interface {
	// ListAllSchedules: semua jadwal yang berlaku, dari semua tunanetra.
	ListAllSchedules(ctx context.Context) ([]Schedule, error)
}

// Reminder mengirim push pengingat jadwal ke tunanetra pemiliknya.
type Reminder struct {
	store    ReminderStore
	notifier Notifier
	loc      *time.Location

	// sent mencatat pengingat yang sudah dikirim (kunci -> kapan boleh dibuang).
	// Disimpan di memori: kalau server restart di dalam rentang pengingat,
	// pengingat itu bisa terkirim sekali lagi.
	mu   sync.Mutex
	sent map[string]time.Time
}

// NewReminder membuat pengecek pengingat. Zona waktu jadwal adalah WIB.
func NewReminder(store ReminderStore, notifier Notifier) *Reminder {
	loc, err := time.LoadLocation("Asia/Jakarta")
	if err != nil {
		// Image Docker minimal kadang tidak membawa database zona waktu.
		loc = time.FixedZone("WIB", 7*60*60)
	}
	return &Reminder{store: store, notifier: notifier, loc: loc, sent: map[string]time.Time{}}
}

// Run memeriksa jadwal tiap beberapa detik sampai ctx dibatalkan.
// Jalankan dengan `go reminder.Run(ctx)`.
func (r *Reminder) Run(ctx context.Context) {
	if r == nil || r.store == nil || r.notifier == nil {
		return
	}
	log.Printf("[pengingat] pengecek jadwal berjalan (tiap %s)", reminderTick)
	t := time.NewTicker(reminderTick)
	defer t.Stop()
	for {
		r.tick(ctx, time.Now())
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

func (r *Reminder) tick(ctx context.Context, now time.Time) {
	list, err := r.store.ListAllSchedules(ctx)
	if err != nil {
		log.Printf("[pengingat] gagal membaca jadwal: %v", err)
		return
	}
	r.forget(now)
	for _, d := range dueReminders(list, now.In(r.loc), reminderWindow) {
		// Jam ikut jadi kunci: kalau jam jadwal diubah, diingatkan lagi.
		key := d.Schedule.ID + "|" + d.Kind + "|" + d.Date + "|" + d.Schedule.Time
		if !r.claim(key, d.OccursAt.Add(reminderWindow)) {
			continue // sudah pernah dikirim
		}

		// Sisa menit dibulatkan ke atas: 5 menit 20 detik -> 6 menit.
		left := 0
		if d.Kind == ReminderBefore {
			left = int((d.OccursAt.Sub(now) + time.Minute - 1) / time.Minute)
		}

		body := buildReminderBody(d.Schedule, d.Kind, left)
				title := "Pengingat Jadwal"
		if d.Kind == ReminderNow {
			title = "Jadwal Sedang Berlangsung"
		}
		sendCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		err = r.notifier.NotifyUser(sendCtx, d.Schedule.TunanetraID,
		title, body, map[string]string{
				"type":             "schedule_reminder",
				"kind":             d.Kind,
				"schedule_id":      d.Schedule.ID,
				"title":            d.Schedule.Title,
				"time":             d.Schedule.Time,
				"reminder_minutes": fmt.Sprint(left),
				// Aplikasi hanya menerima bagian data saat sedang terbuka,
				// jadi teks pengingat ikut dibawa di sini (sama seperti cuaca).
				"message": body,
			})
		cancel()
		if err != nil {
			log.Printf("[pengingat] gagal mengirim %s untuk jadwal %s: %v", d.Kind, d.Schedule.ID, err)
			// Sengaja TIDAK dikirim ulang: sebagian perangkat mungkin sudah
			// menerima, dan pengingat harus 1x saja.
		}
	}
}

// claim: true hanya untuk pemanggil pertama dengan kunci yang sama.
func (r *Reminder) claim(key string, expires time.Time) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.sent[key]; ok {
		return false
	}
	r.sent[key] = expires
	return true
}

func (r *Reminder) release(key string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	delete(r.sent, key)
}

// forget membuang catatan yang jadwalnya sudah lewat.
func (r *Reminder) forget(now time.Time) {
	r.mu.Lock()
	defer r.mu.Unlock()
	for k, expires := range r.sent {
		if now.After(expires) {
			delete(r.sent, k)
		}
	}
}

// dueReminder adalah satu pengingat yang waktunya sudah tiba.
type dueReminder struct {
	Schedule Schedule
	Kind     string
	Date     string    // tanggal kemunculan jadwal (YYYY-MM-DD), bukan tanggal kirim
	OccursAt time.Time // jam jadwalnya
}

// dueReminders memilih pengingat yang harus dikirim sekarang:
//   - "before": kapan pun di dalam [jadwal - reminder_minutes, jadwal)
//   - "now": jadwal jatuh di (now-window, now]
//
// Kemunculan kemarin dan besok ikut diperiksa karena pengingat "sebelum"
// bisa melewati tengah malam.
func dueReminders(list []Schedule, now time.Time, window time.Duration) []dueReminder {
	var out []dueReminder
	loc := now.Location()
	for _, s := range list {
		h, m, ok := parseClock(s.Time)
		if !ok {
			continue
		}
		for off := -1; off <= 1; off++ {
			day := time.Date(now.Year(), now.Month(), now.Day()+off, 0, 0, 0, 0, loc)
			if !occursOn(s, day) {
				continue
			}
			occ := time.Date(day.Year(), day.Month(), day.Day(), h, m, 0, 0, loc)
			date := day.Format("2006-01-02")

			if inWindow(occ, now, window) {
				out = append(out, dueReminder{Schedule: s, Kind: ReminderNow, Date: date, OccursAt: occ})
			}
			if s.ReminderMinutes > 0 {
				before := occ.Add(-time.Duration(s.ReminderMinutes) * time.Minute)
				if !now.Before(before) && now.Before(occ) {
					out = append(out, dueReminder{Schedule: s, Kind: ReminderBefore, Date: date, OccursAt: occ})
				}
			}
		}
	}
	return out
}

func inWindow(t, now time.Time, window time.Duration) bool {
	return !t.After(now) && t.After(now.Add(-window))
}

func parseClock(s string) (h, m int, ok bool) {
	if _, err := fmt.Sscanf(strings.TrimSpace(s), "%d:%d", &h, &m); err != nil {
		return 0, 0, false
	}
	if h < 0 || h > 23 || m < 0 || m > 59 {
		return 0, 0, false
	}
	return h, m, true
}

var weekdayNames = [7]string{"Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"}

// occursOn: apakah jadwal ini muncul pada tanggal d (WIB).
func occursOn(s Schedule, d time.Time) bool {
	var start time.Time
	hasStart := false
	if s.StartDate != nil && strings.TrimSpace(*s.StartDate) != "" {
		if t, err := time.ParseInLocation("2006-01-02", *s.StartDate, d.Location()); err == nil {
			start, hasStart = t, true
		}
	}
	// Jadwal tidak muncul sebelum tanggal mulainya.
	if hasStart && d.Before(start) {
		return false
	}

	switch s.RepeatType {
	case RepeatDaily:
		return true
	case RepeatWeekly:
		want := ""
		if s.Day != nil {
			want = strings.TrimSpace(*s.Day)
		}
		if want == "" && hasStart {
			want = weekdayNames[start.Weekday()]
		}
		return want != "" && strings.EqualFold(want, weekdayNames[d.Weekday()])
	default: // Tidak berulang: hanya di tanggal mulainya.
		return hasStart && d.Equal(start)
	}
}

// buildReminderBody menyusun teks push sesuai jenis pengingat.
func buildReminderBody(s Schedule, kind string, minutesLeft int) string {
	title := strings.TrimSpace(s.Title)
	if title == "" {
		title = "jadwal Anda"
	}
	if kind == ReminderBefore {
		return fmt.Sprintf("%s dimulai %s lagi, pukul %s.",
			title, leadText(minutesLeft), clockText(s.Time))
	}
	return fmt.Sprintf("Sekarang waktunya %s.", title)
}

// leadText: 10 -> "10 menit", 60 -> "1 jam", 90 -> "90 menit".
func leadText(minutes int) string {
	if minutes >= 60 && minutes%60 == 0 {
		return fmt.Sprintf("%d jam", minutes/60)
	}
	return fmt.Sprintf("%d menit", minutes)
}