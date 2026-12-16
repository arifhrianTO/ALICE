package assistant

import (
	"net/http"
	"strings"

	"github.com/gin-gonic/gin"
)

func (h *Handler) Handle(c *gin.Context) {
	var req AskRequest
	if err := c.ShouldBindJSON(&req); err != nil || strings.TrimSpace(req.Question) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"success": false, "message": "Pertanyaan wajib diisi."})
		return
	}
	// Endpoint ini berada di balik middleware.Auth, jadi user_id sudah tersedia.
	// Diisi dari sesi login, bukan dari badan permintaan, supaya jadwal yang
	// dibacakan benar-benar milik pengguna yang bertanya.
	req.UserID = c.GetString("user_id")

	answer, err := h.Ask(c.Request.Context(), req)
	if err != nil {
		c.JSON(http.StatusBadGateway, gin.H{"success": false, "message": "Maaf, ALICE sedang tidak dapat memproses pertanyaan. Silakan coba lagi."})
		return
	}
	c.JSON(http.StatusOK, gin.H{"success": true, "data": answer})
}
