package sessiontoken

import (
	"strings"
	"testing"
)

func TestHashDeterministic(t *testing.T) {
	if Hash("token-a") != Hash("token-a") {
		t.Fatal("Hash harus mengembalikan nilai yang sama untuk input sama")
	}
	if Hash("token-a") == Hash("token-b") {
		t.Fatal("token berbeda harus menghasilkan hash berbeda")
	}
}

func TestHashFormat(t *testing.T) {
	h := Hash("contoh-token")
	if len(h) != 64 {
		t.Fatalf("panjang hash = %d, ingin 64", len(h))
	}
	if strings.ToLower(h) != h {
		t.Fatalf("hash harus hex huruf kecil, dapat %q", h)
	}
	if h == "contoh-token" {
		t.Fatal("hash tidak boleh sama dengan token asli")
	}
}
