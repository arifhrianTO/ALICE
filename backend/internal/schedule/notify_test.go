package schedule

import (
	"strings"
	"testing"
)

func TestBuildRespondBody(t *testing.T) {
	cases := []struct {
		name         string
		action       string
		title        string
		time         string
		accept       bool
		gone         bool
		wantContains []string
	}{
		{
			name: "setuju tambah", action: ActionTambah, title: "Senam", time: "07:00",
			accept: true, gone: false,
			wantContains: []string{"Rani", "menyetujui", "penambahan", "Senam", "07.00", "akan diulangi", "setiap hari"},
		},
		{
			name: "tolak ubah", action: ActionUbah, title: "Doa", time: "18:30",
			accept: false, gone: false,
			wantContains: []string{"Rani", "menolak", "perubahan", "Doa", "18.30", "setiap hari"},
		},
		{
			name: "setuju hapus", action: ActionHapus, title: "Makan", time: "12:00",
			accept: true, gone: false,
			wantContains: []string{"menyetujui", "penghapusan", "Makan", "setiap hari"},
		},
		{
			name: "jadwal hilang", action: ActionUbah, title: "Doa", time: "18:30",
			accept: true, gone: true,
			wantContains: []string{"Rani", "tidak dapat menyetujui", "tidak ada", "setiap hari"},
		},
	}

	for _, c := range cases {
		got := buildRespondBody("Rani", c.action, c.title, c.time, "setiap hari", c.accept, c.gone)
		for _, want := range c.wantContains {
			if !strings.Contains(got, want) {
				t.Errorf("%s: hasil %q tidak memuat %q", c.name, got, want)
			}
		}
	}
}

func TestBuildRespondBodyFallback(t *testing.T) {
	got := buildRespondBody("", ActionTambah, "", "", "setiap hari", true, false)
	if !strings.Contains(got, "Tunanetra") {
		t.Errorf("nama kosong harus memakai sebutan umum, dapat %q", got)
	}
	if !strings.Contains(got, "tanpa judul") {
		t.Errorf("judul kosong harus memakai sebutan umum, dapat %q", got)
	}
}

func TestBuildAutoRejectBody(t *testing.T) {
	got := buildAutoRejectBody("Rani", ActionUbah, "Olahraga", "06:15")
	for _, want := range []string{"Rani", "menghapus", "Olahraga", "06.15", "perubahan", "otomatis ditolak"} {
		if !strings.Contains(got, want) {
			t.Errorf("hasil %q tidak memuat %q", got, want)
		}
	}
}
