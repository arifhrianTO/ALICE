package monitoring

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var (
	// ErrNotFound: tunanetra tidak ada, atau pemanggil bukan dirinya sendiri
	// dan bukan pendamping yang berstatus "Terhubung".
	// Sengaja satu error agar tidak membocorkan apakah tunanetra itu ada.
	ErrNotFound = errors.New("monitoring: data tunanetra tidak ditemukan")
)

// Repository adalah kontrak akses data pantauan tunanetra.
type Repository interface {
	// GetStatus: data pantauan terakhir. Boleh dibaca oleh tunanetra itu
	// sendiri atau pendamping yang Terhubung dengannya.
	GetStatus(ctx context.Context, userID, tunanetraID string) (*Status, error)

	// UpdateMyStatus: aplikasi tunanetra mengirim lokasi, baterai, dan suhu
	// miliknya sendiri. last_seen_at diisi otomatis.
	UpdateMyStatus(ctx context.Context, userID string, in UpdateInput) error

	// LogDenied: mencatat percobaan akses yang ditolak (unauthorized action)
	// ke audit_logs dengan result 'DENIED'. Trigger fn_audit_trail hanya
	// menangkap perubahan data, sedangkan request yang ditolak tidak
	// mengubah apa pun, jadi harus dicatat dari aplikasi.
	LogDenied(ctx context.Context, ev DeniedEvent) error
}

// DeniedEvent: satu percobaan akses yang ditolak. Sengaja tidak memuat
// token maupun isi request.
type DeniedEvent struct {
	ActorID     string // user_id pelaku
	Action      string // contoh: UNAUTHORIZED_ACTION
	ObjectTable string
	ObjectID    string
	Route       string
	Method      string
	StatusCode  int
	IP          string
	Reason      string
}

type postgresRepository struct {
	pool *pgxpool.Pool
}

func NewRepository(pool *pgxpool.Pool) Repository {
	return &postgresRepository{pool: pool}
}

func (r *postgresRepository) GetStatus(ctx context.Context, userID, tunanetraID string) (*Status, error) {
	// Izin baca dicek di query yang sama: pemilik sendiri, atau pendamping
	// yang berstatus Terhubung di tabel request.
	//
	// Online dihitung dari dua syarat: flag is_online (false setelah logout)
	// dan heartbeat terakhir masih segar (<= 45 detik). Jadi perangkat yang
	// mati, jaringan putus, atau aplikasi ditutup otomatis dianggap offline.
	const query = `
		SELECT v.user_id::text, v.latitude, v.longitude, v.location_address,
		       v.battery_level::int, v.temperature_c::float8,
		       to_char(v.last_seen_at, 'YYYY-MM-DD"T"HH24:MI:SS'),
		       (v.is_online AND v.last_seen_at IS NOT NULL
		        AND v.last_seen_at >= now() - interval '45 seconds') AS is_online,
		       CASE WHEN v.last_seen_at IS NULL THEN NULL
		            ELSE GREATEST(0, EXTRACT(EPOCH FROM (now() - v.last_seen_at))::int)
		       END AS seconds_since_seen
		FROM public.visually_impaired v
		WHERE v.user_id = $2::uuid
		  AND (
		      $1::uuid = $2::uuid
		      OR EXISTS (
		          SELECT 1 FROM public.request r
		          WHERE r.companion_id = $1::uuid
		            AND r.visually_impaired_id = $2::uuid
		            AND r.status = 'Terhubung'
		      )
		  )`

	var s Status
	err := r.pool.QueryRow(ctx, query, userID, tunanetraID).Scan(
		&s.TunanetraID, &s.Latitude, &s.Longitude, &s.Address,
		&s.BatteryLevel, &s.Temperature, &s.LastSeenAt,
		&s.IsOnline, &s.SecondsSinceSeen,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("ambil data pantauan: %w", err)
	}
	return &s, nil
}

func (r *postgresRepository) UpdateMyStatus(ctx context.Context, userID string, in UpdateInput) error {
	// Alamat lama tidak berlaku lagi kalau koordinat berganti, jadi alamat
	// ikut diganti (atau dikosongkan) setiap kali koordinat dikirim.
	const query = `
		UPDATE public.visually_impaired
		SET latitude      = COALESCE($2::float8, latitude),
		    longitude     = COALESCE($3::float8, longitude),
		    location_address = CASE WHEN $2::float8 IS NOT NULL THEN $4::text ELSE location_address END,
		    battery_level = COALESCE($5::smallint, battery_level),
		    temperature_c = COALESCE($6::numeric, temperature_c),
		    last_seen_at  = now(),
		    is_online     = true
		WHERE user_id = $1::uuid`

	tag, err := r.pool.Exec(ctx, query,
		userID, in.Latitude, in.Longitude, in.Address, in.BatteryLevel, in.Temperature,
	)
	if err != nil {
		return fmt.Errorf("simpan data pantauan: %w", err)
	}
	// Tidak ada baris: akun ini bukan tunanetra.
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

func (r *postgresRepository) LogDenied(ctx context.Context, ev DeniedEvent) error {
	payload, err := json.Marshal(map[string]any{
		"route":       ev.Route,
		"method":      ev.Method,
		"status_code": ev.StatusCode,
		"ip_address":  ev.IP,
		"reason":      ev.Reason,
	})
	if err != nil {
		return fmt.Errorf("susun payload audit: %w", err)
	}

	const query = `
		INSERT INTO public.audit_logs
			(actor_id, actor_type, event_type, action, object_type, object_id,
			 route, method, result, status_code, ip_address, details)
		VALUES ($1, 'user', $2, 'UPDATE_MONITORING', $3, $4,
			 $5, $6, 'DENIED', $7, $8, $9)`

	if _, err := r.pool.Exec(ctx, query,
		ev.ActorID, ev.Action, ev.ObjectTable, ev.ObjectID,
		ev.Route, ev.Method, ev.StatusCode, ev.IP, string(payload),
	); err != nil {
		return fmt.Errorf("catat audit denied: %w", err)
	}
	return nil
}
