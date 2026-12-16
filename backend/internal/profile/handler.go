package profile

import (
	"errors"
	"io"
	"log"
	"net/http"

	"alice-backend/internal/shared/response"

	"github.com/gin-gonic/gin"
)

// Handler menerjemahkan HTTP menjadi panggilan Service.
//
// Sama seperti handler lain: tidak ada aturan bisnis di sini.
type Handler struct {
	svc *Service
}

// NewHandler adalah constructor.
func NewHandler(svc *Service) *Handler {
	return &Handler{svc: svc}
}

// Get melayani `GET /api/profile`.
//
// user_id diambil dari context yang sudah diisi middleware.Auth.
func (h *Handler) Get(c *gin.Context) {
	res, err := h.svc.Get(c.Request.Context(), c.GetString("user_id"))
	if err != nil {
		writeError(c, err)
		return
	}

	c.JSON(http.StatusOK, response.OK("profil berhasil diambil", res))
}

// Update melayani `PUT /api/profile`.
func (h *Handler) Update(c *gin.Context) {
	var req UpdateRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, response.Fail("format JSON tidak valid"))
		return
	}

	res, err := h.svc.Update(c.Request.Context(), c.GetString("user_id"), UpdateInput{
		Name:        req.Name,
		PhoneNumber: req.PhoneNumber,
		Address:     req.Address,
	})
	if err != nil {
		writeError(c, err)
		return
	}

	c.JSON(http.StatusOK, response.OK("profil berhasil diperbarui", res))
}

// UploadPhoto melayani `POST /api/profile/photo`.
//
// Badan permintaan berupa multipart/form-data dengan satu field bernama
// "photo". Ukuran yang dibaca dibatasi dua kali: MaxBytesReader memutus
// permintaan yang terlalu besar sebelum dibaca penuh, lalu LimitReader
// menjaga isi file itu sendiri.
func (h *Handler) UploadPhoto(c *gin.Context) {
	// Sisakan 1 MB untuk pembungkus multipart di luar isi file.
	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, MaxPhotoBytes+1<<20)

	fileHeader, err := c.FormFile("photo")
	if err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			c.JSON(http.StatusRequestEntityTooLarge, response.Fail("ukuran foto maksimal 5 MB"))
			return
		}
		c.JSON(http.StatusBadRequest, response.Fail("file foto tidak ditemukan"))
		return
	}

	file, err := fileHeader.Open()
	if err != nil {
		c.JSON(http.StatusBadRequest, response.Fail("file foto tidak bisa dibaca"))
		return
	}
	defer file.Close()

	// Baca satu byte lebih banyak dari batas, supaya Service bisa
	// membedakan "tepat 5 MB" dari "lebih dari 5 MB".
	data, err := io.ReadAll(io.LimitReader(file, MaxPhotoBytes+1))
	if err != nil {
		c.JSON(http.StatusBadRequest, response.Fail("file foto tidak bisa dibaca"))
		return
	}

	res, err := h.svc.SetPhoto(c.Request.Context(), c.GetString("user_id"), data)
	if err != nil {
		writeError(c, err)
		return
	}

	c.JSON(http.StatusOK, response.OK("foto profil berhasil diperbarui", res))
}

// DeletePhoto melayani `DELETE /api/profile/photo`.
func (h *Handler) DeletePhoto(c *gin.Context) {
	res, err := h.svc.RemovePhoto(c.Request.Context(), c.GetString("user_id"))
	if err != nil {
		writeError(c, err)
		return
	}

	c.JSON(http.StatusOK, response.OK("foto profil berhasil dihapus", res))
}


// writeError memilih kode status HTTP yang pantas.
func writeError(c *gin.Context, err error) {
	var ve *ValidationError

	switch {
	case errors.As(err, &ve):
		c.JSON(http.StatusBadRequest, response.Fail(ve.Message))

	case errors.Is(err, ErrNotFound):
		c.JSON(http.StatusNotFound, response.Fail(err.Error()))

	default:
		log.Printf("[ERROR] profil gagal: %v", err)
		c.JSON(http.StatusInternalServerError, response.Fail("terjadi kesalahan pada server"))
	}
}
