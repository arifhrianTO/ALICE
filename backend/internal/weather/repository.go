package weather

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Repository adalah kontrak akses data untuk fitur peringatan cuaca.
type Repository interface {
	// ListLocations mengembalikan tunanetra yang punya koordinat dan
	// lokasinya masih segar (last_seen_at tidak lebih tua dari maxAge).
	ListLocations(ctx context.Context, maxAge time.Duration) ([]Target, error)

	// GetState mengambil kondisi peringatan terakhir. Mengembalikan
	// (nil, nil) kalau pengguna belum pernah menerima peringatan.
	GetState(ctx context.Context, userID string) (*State, error)

	// SaveAlert menyimpan/memperbarui kondisi peringatan terakhir.
	SaveAlert(ctx context.Context, userID string, kind Kind, severity Severity, sentAt time.Time) error
}

type postgresRepository struct {
	pool *pgxpool.Pool
}

// NewRepository merakit Repository dari kolam koneksi PostgreSQL.
func NewRepository(pool *pgxpool.Pool) Repository {
	return &postgresRepository{pool: pool}
}

func (r *postgresRepository) ListLocations(ctx context.Context, maxAge time.Duration) ([]Target, error) {
	// make_interval menerima detik sebagai angka, jadi tidak bergantung pada
	// cara pgx meng-encode time.Duration.
	const query = `
		SELECT user_id::text, latitude, longitude
		FROM public.visually_impaired
		WHERE latitude IS NOT NULL
		  AND longitude IS NOT NULL
		  AND last_seen_at IS NOT NULL
		  AND last_seen_at >= now() - make_interval(secs => $1)`

	rows, err := r.pool.Query(ctx, query, maxAge.Seconds())
	if err != nil {
		return nil, fmt.Errorf("ambil daftar lokasi: %w", err)
	}
	defer rows.Close()

	var targets []Target
	for rows.Next() {
		var t Target
		if err := rows.Scan(&t.UserID, &t.Lat, &t.Lon); err != nil {
			return nil, fmt.Errorf("baca baris lokasi: %w", err)
		}
		targets = append(targets, t)
	}
	return targets, rows.Err()
}

func (r *postgresRepository) GetState(ctx context.Context, userID string) (*State, error) {
	// Jeda dihitung di database: now() dan last_sent_at sama-sama memakai
	// zona waktu sesi, jadi hasilnya tetap benar walau kolomnya bertipe
	// timestamp tanpa zona waktu.
	const query = `
		SELECT last_kind, last_severity,
		       EXTRACT(EPOCH FROM (now() - last_sent_at))::float8
		FROM public.weather_alert_state
		WHERE user_id = $1::uuid`

	var (
		kind     *string
		severity *string
		since    *float64
	)
	err := r.pool.QueryRow(ctx, query, userID).Scan(&kind, &severity, &since)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("ambil state peringatan: %w", err)
	}

	s := &State{UserID: userID, SinceLastSeconds: since}
	if kind != nil {
		s.LastKind = *kind
	}
	if severity != nil {
		s.LastSeverity = *severity
	}
	return s, nil
}

func (r *postgresRepository) SaveAlert(ctx context.Context, userID string, kind Kind, severity Severity, sentAt time.Time) error {
	const query = `
		INSERT INTO public.weather_alert_state
		    (user_id, last_kind, last_severity, last_sent_at, updated_at)
		VALUES ($1::uuid, $2, $3, $4, now())
		ON CONFLICT (user_id) DO UPDATE
		SET last_kind     = EXCLUDED.last_kind,
		    last_severity = EXCLUDED.last_severity,
		    last_sent_at  = EXCLUDED.last_sent_at,
		    updated_at    = now()`

	if _, err := r.pool.Exec(ctx, query, userID, string(kind), string(severity), sentAt); err != nil {
		return fmt.Errorf("simpan state peringatan: %w", err)
	}
	return nil
}
