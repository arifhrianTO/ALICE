# Dockerfile backend ALICE.
#
# Cara pakai (dari folder root repo, tempat docker-compose.yml berada):
#   docker compose up -d --build
#
# Build dua tahap supaya image akhirnya kecil: tahap "build" berisi seluruh
# toolchain Go (+-300 MB), tahap "runtime" hanya membawa binary hasilnya.
# Jadi Go tidak perlu diinstall di server tujuan.

# ------------------------------------------------------------ tahap 1: build

# Versi patch sengaja dipatok persis sama dengan `go 1.26.6` di go.mod,
# supaya build tidak perlu mengunduh toolchain lain di tengah jalan.
FROM golang:1.26.6-alpine AS build

# Server deploy RAM-nya sekitar 2 GB. Batasi jumlah paket yang dikompilasi
# bersamaan supaya build tidak kehabisan memori (OOM) dan bikin VPS hang.
ENV GOFLAGS=-p=2

# Binary statis: semua dependensi (pgx, firebase, grpc) murni Go, jadi tidak
# butuh libc. Hasilnya bisa jalan di image alpine yang ramping.
ENV CGO_ENABLED=0

WORKDIR /src

# Salin manifes dependensi lebih dulu, supaya layer `go mod download`
# hanya diulang kalau go.mod / go.sum benar-benar berubah.
COPY go.mod go.sum ./
RUN go mod download

COPY . .

# -trimpath  : buang path lokal dari binary
# -ldflags   : -s -w membuang tabel simbol & info debug -> binary lebih kecil
RUN go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

# ---------------------------------------------------------- tahap 2: runtime

FROM alpine:3.21

# ca-certificates WAJIB: backend memanggil Google, Facebook, dan Firebase
# lewat HTTPS. Tanpa ini, verifikasi token gagal dengan error sertifikat.
# tzdata dipakai karena jadwal & audit log memakai waktu lokal.
RUN apk add --no-cache ca-certificates tzdata \
 && adduser -D -u 10001 app

WORKDIR /app

# Hanya binary yang dibawa. File .env dan service-account.json TIDAK
# di-COPY; keduanya disuntikkan lewat volume/docker-compose (lihat
# .dockerignore dan docker-compose.yml).
COPY --from=build /out/server /app/server

# Jalankan sebagai user biasa, bukan root.
USER app

EXPOSE 8080

ENTRYPOINT ["/app/server"]
