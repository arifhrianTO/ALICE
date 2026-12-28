// Package sessiontoken mengurus representasi token sesi sebelum disimpan
// atau dicocokkan di database.
//
// Token asli hanya dipegang klien. Database menyimpan SHA-256(token) dalam
// bentuk hex, sehingga isi tabel "session" yang bocor tidak bisa langsung
// dipakai sebagai bearer token.
package sessiontoken

import (
	"crypto/sha256"
	"encoding/hex"
)

// Hash mengembalikan representasi hex SHA-256 dari token sesi.
//
// Panjang hasilnya selalu 64 karakter, sama dengan panjang token asli
// (32 byte acak dalam hex), jadi kolom session_token tidak perlu diubah.
func Hash(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}
