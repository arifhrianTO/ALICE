// Package profile mengurus tampilan dan perubahan profil pengguna.
//
// Kenapa bukan bagian dari auth? Karena auth mengurus PROSES masuk,
// sedangkan profil mengurus DATA yang ditampilkan setelah masuk. Keduanya
// punya alasan hidup yang berbeda.
//
// Package ini tidak menulis SQL. Semua akses tabel tetap lewat
// user.Repository, karena tabel "user" dan "companion" milik fitur user.
package profile

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	"alice-backend/internal/shared/validation"
	"alice-backend/internal/user"
)

// ValidationError berarti isian tidak memenuhi aturan. Pesannya sudah
// ramah-pengguna dan diteruskan apa adanya ke aplikasi.
type ValidationError struct {
	Message string
}

func (e *ValidationError) Error() string { return e.Message }

// ErrNotFound dikembalikan kalau user_id di token tidak punya baris
// di tabel "user". Ini seharusnya tidak terjadi pada token yang sah,
// tapi tetap ditangani supaya tidak menjadi panic.
var ErrNotFound = errors.New("profil tidak ditemukan")

func invalid(message string) error {
	return &ValidationError{Message: message}
}

// UpdateInput adalah data yang boleh diubah lewat halaman profil.
type UpdateInput struct {
	Name        string
	PhoneNumber string
	Address     string
}

const (
	// MaxPhotoBytes adalah batas ukuran foto profil (5 MB). Handler juga
	// memakainya untuk membatasi berapa banyak data yang dibaca.
	MaxPhotoBytes = 5 << 20

	// photoDir adalah subfolder di dalam folder unggahan.
	photoDir = "profile"
)

// photoExtensions memetakan jenis isi file yang diterima ke ekstensinya.
var photoExtensions = map[string]string{
	"image/jpeg": ".jpg",
	"image/png":  ".png",
	"image/webp": ".webp",
}

// Service adalah logika bisnis fitur profil.
type Service struct {
	users     user.Repository
	uploadDir string
}

// NewService merakit Service dengan repository pengguna dan folder
// tempat file unggahan disimpan.
func NewService(users user.Repository, uploadDir string) *Service {
	return &Service{users: users, uploadDir: uploadDir}
}

// Get mengambil profil lengkap berdasarkan user_id dari token.
func (s *Service) Get(ctx context.Context, userID string) (*ProfileResponse, error) {
	p, err := s.users.FindProfile(ctx, userID)
	if err != nil {
		return nil, err
	}
	if p == nil {
		return nil, ErrNotFound
	}
	return toResponse(p), nil
}

// Update memvalidasi lalu menyimpan perubahan profil.
//
// Aturan telepon mengikuti pendaftaran: wajib untuk pendamping. Alamat
// tetap opsional. Untuk tunanetra, telepon & alamat diabaikan karena
// tabel profilnya tidak punya kolom itu.
func (s *Service) Update(ctx context.Context, userID string, in UpdateInput) (*ProfileResponse, error) {
	current, err := s.users.FindProfile(ctx, userID)
	if err != nil {
		return nil, err
	}
	if current == nil {
		return nil, ErrNotFound
	}

	name := strings.TrimSpace(in.Name)
	if name == "" {
		return nil, invalid("nama pengguna wajib diisi")
	}

	var phoneNumber, address *string
	if current.Role == user.RolePendamping {
		// Nomor telepon boleh kosong di sini: akun OAuth (Google/Facebook)
		// belum tentu punya nomor. Kalau diisi, tetap divalidasi.
		if strings.TrimSpace(in.PhoneNumber) != "" {
			phone, err := validation.NormalizePhone(in.PhoneNumber)
			if err != nil {
				return nil, invalid(err.Error())
			}
			phoneNumber = &phone
		}

		addr, err := validation.NormalizeAddress(in.Address)
		if err != nil {
			return nil, invalid(err.Error())
		}
		if addr != "" {
			address = &addr
		}
	}

	if err := s.users.UpdateProfile(ctx, userID, name, phoneNumber, address); err != nil {
		return nil, err
	}

	return s.Get(ctx, userID)
}
// SetPhoto memvalidasi gambar, menyimpannya sebagai file, lalu mencatat
// alamatnya di database. Hanya pendamping yang boleh punya foto.
func (s *Service) SetPhoto(ctx context.Context, userID string, data []byte) (*ProfileResponse, error) {
	current, err := s.users.FindProfile(ctx, userID)
	if err != nil {
		return nil, err
	}
	if current == nil {
		return nil, ErrNotFound
	}
	if current.Role != user.RolePendamping {
		return nil, invalid("hanya pendamping yang dapat mengubah foto profil")
	}
	if len(data) == 0 {
		return nil, invalid("file foto kosong")
	}
	if len(data) > MaxPhotoBytes {
		return nil, invalid("ukuran foto maksimal 5 MB")
	}

	// Jenis file dibaca dari ISI-nya, bukan dari nama atau header kiriman
	// klien, karena keduanya bisa dipalsukan.
	ext, ok := photoExtensions[http.DetectContentType(data)]
	if !ok {
		return nil, invalid("foto harus berformat JPEG, PNG, atau WebP")
	}

	dir := filepath.Join(s.uploadDir, photoDir)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, fmt.Errorf("buat folder foto: %w", err)
	}

	// Nama acak: tidak bisa ditebak, dan tiap unggahan punya alamat baru
	// sehingga aplikasi tidak menampilkan foto lama dari cache.
	var raw [16]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return nil, fmt.Errorf("buat nama foto: %w", err)
	}
	filename := hex.EncodeToString(raw[:]) + ext

	if err := os.WriteFile(filepath.Join(dir, filename), data, 0o644); err != nil {
		return nil, fmt.Errorf("simpan file foto: %w", err)
	}

	photoURL := "/uploads/" + photoDir + "/" + filename
	if err := s.users.SetPhotoURL(ctx, userID, &photoURL); err != nil {
		// Database gagal: buang file yang baru ditulis supaya tidak yatim.
		_ = os.Remove(filepath.Join(dir, filename))
		return nil, err
	}

	s.removeFile(current.PhotoURL)
	return s.Get(ctx, userID)
}

// RemovePhoto menghapus foto profil, sehingga aplikasi kembali
// menampilkan avatar bawaan.
func (s *Service) RemovePhoto(ctx context.Context, userID string) (*ProfileResponse, error) {
	current, err := s.users.FindProfile(ctx, userID)
	if err != nil {
		return nil, err
	}
	if current == nil {
		return nil, ErrNotFound
	}

	if err := s.users.SetPhotoURL(ctx, userID, nil); err != nil {
		return nil, err
	}

	s.removeFile(current.PhotoURL)
	return s.Get(ctx, userID)
}

// removeFile menghapus file foto lama. Kegagalan diabaikan: file yatim
// tidak merusak apa pun, dan tidak boleh menggagalkan permintaan pengguna.
//
// Hanya alamat di bawah /uploads/profile/ yang diproses, dan hanya nama
// filenya yang dipakai (filepath.Base), supaya nilai aneh di database
// tidak bisa dipakai untuk menghapus file di luar folder foto.
func (s *Service) removeFile(photoURL *string) {
	if photoURL == nil {
		return
	}
	prefix := "/uploads/" + photoDir + "/"
	if !strings.HasPrefix(*photoURL, prefix) {
		return
	}
	name := filepath.Base(*photoURL)
	_ = os.Remove(filepath.Join(s.uploadDir, photoDir, name))
}

// toResponse mengubah struct database menjadi bentuk JSON yang aman.
//
// Field pointer (boleh NULL) diubah menjadi string kosong supaya
// aplikasi Flutter tidak perlu menangani null di setiap tempat.
func toResponse(p *user.Profile) *ProfileResponse {
	res := &ProfileResponse{
		UserID: p.UserID,
		Name:   p.Name,
		Role:   p.Role,
	}
	if p.Email != nil {
		res.Email = *p.Email
	}
	if p.PhoneNumber != nil {
		res.PhoneNumber = *p.PhoneNumber
	}
	if p.Address != nil {
		res.Address = *p.Address
	}
	if p.PhotoURL != nil {
		res.PhotoURL = *p.PhotoURL
	}
	return res
}