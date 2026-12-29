package tunanetra

import "context"

// Service adalah logika bisnis fitur tunanetra.
//
// Akses data tetap lewat Repository; service hanya merapikan bentuk hasil.
type Service struct {
	repo Repository
}

// NewService merakit Service dengan repository tunanetra.
func NewService(repo Repository) *Service {
	return &Service{repo: repo}
}

// ListAccounts mengembalikan daftar akun pengguna tunanetra yang
// benar-benar terdaftar di aplikasi, diurutkan menurut nama, beserta
// status pengajuan tautan milik pendamping [companionID].
//
// Hanya peran "tunanetra" yang diambil; pendamping tidak ikut.
func (s *Service) ListAccounts(ctx context.Context, companionID string) ([]AccountItem, error) {
	items, err := s.repo.ListAccounts(ctx, companionID)
	if err != nil {
		return nil, err
	}
	if items == nil {
		items = []AccountItem{}
	}
	return items, nil
}
