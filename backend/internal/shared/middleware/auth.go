package middleware

import (
	"errors"
	"net/http"
	"strings"

	"alice-backend/internal/shared/response"
	"alice-backend/internal/shared/sessiontoken"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Auth memverifikasi token sesi dari header Authorization Bearer.
func Auth(db *pgxpool.Pool) gin.HandlerFunc {
	return func(c *gin.Context) {
		authHeader := c.GetHeader("Authorization")
		if authHeader == "" {
			c.AbortWithStatusJSON(http.StatusUnauthorized, response.Fail("token autentikasi tidak ditemukan"))
			return
		}

		parts := strings.SplitN(authHeader, " ", 2)
		if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
			c.AbortWithStatusJSON(http.StatusUnauthorized, response.Fail("format Authorization harus Bearer <token>"))
			return
		}

		token := strings.TrimSpace(parts[1])
		if token == "" {
			c.AbortWithStatusJSON(http.StatusUnauthorized, response.Fail("token tidak boleh kosong"))
			return
		}

		const query = `
			SELECT s.user_id, u.role::text
			FROM "session" s
			JOIN "user" u ON u.user_id = s.user_id
			WHERE s.session_token = $1 AND s.expired_at > CURRENT_TIMESTAMP`

		var userID, role string
		err := db.QueryRow(c.Request.Context(), query, sessiontoken.Hash(token)).Scan(&userID, &role)
		if errors.Is(err, pgx.ErrNoRows) {
			c.AbortWithStatusJSON(http.StatusUnauthorized, response.Fail("sesi tidak valid atau sudah kedaluwarsa"))
			return
		}
		if err != nil {
			// Gangguan database bukan salah token; jangan dilaporkan 401.
			c.AbortWithStatusJSON(http.StatusInternalServerError, response.Fail("terjadi kesalahan pada server"))
			return
		}

		c.Set("user_id", userID)
		c.Set("user_role", role)
		c.Next()
	}
}
