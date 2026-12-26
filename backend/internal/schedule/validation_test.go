package schedule

import "testing"

func strPtr(s string) *string { return &s }

func intPtr(i int) *int { return &i }

func TestValidateOwn(t *testing.T) {
	tests := []struct {
		name string
		req  ownRequest
		want string // "" = valid
	}{
		{
			name: "valid minimal sekali",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20")},
			want: "",
		},
		{
			name: "valid harian dengan tanggal",
			req:  ownRequest{Title: "Minum obat", Time: "08:30", RepeatType: RepeatDaily, StartDate: strPtr("2026-12-20")},
			want: "",
		},
		{
			name: "valid mingguan dengan tanggal (hari diturunkan)",
			req:  ownRequest{Title: "Les", Time: "15:00", RepeatType: RepeatWeekly, StartDate: strPtr("2026-12-20")},
			want: "",
		},
		{
			name: "judul kosong",
			req:  ownRequest{Time: "07:00", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20")},
			want: "judul jadwal wajib diisi",
		},
		{
			name: "judul terlalu panjang",
			req:  ownRequest{Title: string(make([]rune, 101)), Time: "07:00", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20")},
			want: "judul maksimal 100 karakter",
		},
		{
			name: "jam kosong",
			req:  ownRequest{Title: "Senam", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20")},
			want: "jam jadwal wajib diisi",
		},
		{
			name: "jam salah format",
			req:  ownRequest{Title: "Senam", Time: "25:00", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20")},
			want: "time harus berformat HH:MM",
		},
		{
			name: "repeat tidak dikenal",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: "Sering", StartDate: strPtr("2026-12-20")},
			want: "repeat_type tidak valid",
		},
		{
			name: "hari tidak dikenal",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: RepeatWeekly, Day: strPtr("Sennein")},
			want: "day tidak valid",
		},
		{
			name: "berulang tanpa tanggal",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: RepeatDaily},
			want: "tanggal wajib diisi untuk jadwal yang berulang",
		},
		{
			name: "start_date salah format",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: RepeatNone, StartDate: strPtr("20-12-2026")},
			want: "start_date harus berformat YYYY-MM-DD",
		},
		{
			name: "reminder di luar batas",
			req:  ownRequest{Title: "Senam", Time: "07:00", RepeatType: RepeatNone, StartDate: strPtr("2026-12-20"), ReminderMinutes: intPtr(2000)},
			want: "reminder_minutes harus antara 0 dan 1440",
		},
		{
			name: "repeat kosong memakai default",
			req:  ownRequest{Title: "Senam", Time: "07:00", StartDate: strPtr("2026-12-20")},
			want: "",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			req := tt.req
			if got := validateOwn(&req); got != tt.want {
				t.Fatalf("validateOwn() = %q, want %q", got, tt.want)
			}
		})
	}
}
