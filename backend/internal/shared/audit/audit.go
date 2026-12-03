package audit

import (
	"context"
	"encoding/json"
	"log"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Record tulis audit log semantik langsung ke tabel audit_logs.
// ponytail: query synchronous; ganti buffered channel/worker pool jika throughput tinggi.
func Record(ctx context.Context, pool *pgxpool.Pool, actor, action, table, objectID, result string) error {
	if pool == nil {
		return nil
	}
	const q = `
		INSERT INTO audit_logs (actor, action, object_table, object_id, result)
		VALUES ($1, $2, $3, $4, $5)`

	_, err := pool.Exec(ctx, q, actor, action, table, objectID, result)
	if err != nil {
		log.Printf("audit insert gagal: %v", err)
	}
	return err
}

// RecordAuthLogin menulis event LOGIN ke tabel audit_logs versi BARU
// (skema Praktikum Minggu 9): actor_id, actor_type, event_type, action,
// object_type, object_id, route, method, result, status_code, ip_address,
// details.
//
// details TIDAK boleh memuat password maupun token.
func RecordAuthLogin(ctx context.Context, pool *pgxpool.Pool,
	actorID, actorType, eventType, result string, statusCode int, details map[string]any) error {
	if pool == nil {
		return nil
	}

	const q = `
		INSERT INTO audit_logs
			(actor_id, actor_type, event_type, action, object_type, object_id,
			 route, method, result, status_code, ip_address, details)
		VALUES
			(NULLIF($1, ''), $2, $3, 'LOGIN', 'user', NULLIF($1, ''),
			 '/api/auth/login', 'POST', $4, $5, '127.0.0.1', $6::jsonb)`

	payload, err := json.Marshal(details)
	if err != nil {
		return err
	}

	_, err = pool.Exec(ctx, q, actorID, actorType, eventType, result, statusCode, string(payload))
	if err != nil {
		log.Printf("audit login insert gagal: %v", err)
	}
	return err
}
