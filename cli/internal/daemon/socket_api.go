package daemon

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, err error, fallbackStatus int) {
	switch {
	case errors.Is(err, ErrNotPaired), errors.Is(err, ErrPortInUse):
		http.Error(w, err.Error(), http.StatusConflict)
	case errors.Is(err, ErrInvalidPairingURI), errors.Is(err, ErrInvalidConfig):
		http.Error(w, err.Error(), http.StatusBadRequest)
	case errors.Is(err, ErrRecentNotFound), errors.Is(err, ErrGuestNotFound):
		http.Error(w, err.Error(), http.StatusNotFound)
	case errors.Is(err, ErrRelayClose):
		http.Error(w, err.Error(), http.StatusBadGateway)
	default:
		http.Error(w, err.Error(), fallbackStatus)
	}
}

func (d *Daemon) socketMux(rootCtx context.Context) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /status", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, d.Status())
	})
	mux.HandleFunc("POST /init", func(w http.ResponseWriter, r *http.Request) {
		var req InitRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil && !errors.Is(err, io.EOF) {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		st, err := d.Init(req)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("POST /pair", func(w http.ResponseWriter, r *http.Request) {
		var req PairRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		st, err := d.Pair(req)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("GET /pairing-uri", func(w http.ResponseWriter, r *http.Request) {
		uri, err := d.PairingURI()
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, map[string]string{"pairing_uri": uri})
	})
	mux.HandleFunc("POST /reset", func(w http.ResponseWriter, r *http.Request) {
		st, err := d.Reset()
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("POST /config", func(w http.ResponseWriter, r *http.Request) {
		var req ConfigUpdateRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		st, err := d.UpdateConfig(req)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("POST /pause", func(w http.ResponseWriter, r *http.Request) {
		d.paused.Store(true)
		d.emit(Event{Type: "status_changed"})
		writeJSON(w, d.Status())
	})
	mux.HandleFunc("POST /resume", func(w http.ResponseWriter, r *http.Request) {
		d.paused.Store(false)
		d.emit(Event{Type: "status_changed"})
		writeJSON(w, d.Status())
	})
	mux.HandleFunc("POST /push", func(w http.ResponseWriter, r *http.Request) {
		r.Body = http.MaxBytesReader(w, r.Body, crypto.MaxEnvelopeBytes+64*1024)
		var body struct {
			Text            string  `json:"text"`
			ImagePath       string  `json:"image_path"`
			ImageBase64     string  `json:"image_base64"`
			FilePath        string  `json:"file_path"`
			Mime            string  `json:"mime"`
			Filename        string  `json:"filename"`
			Width           int     `json:"width"`
			Height          int     `json:"height"`
			Duration        float64 `json:"duration"`
			ThumbnailBase64 string  `json:"thumbnail_base64"`
			BatchID         string  `json:"batch_id"`
			BatchIndex      int     `json:"batch_index"`
			BatchTotal      int     `json:"batch_total"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil && !errors.Is(err, io.EOF) {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		batch := crypto.BatchMeta{ID: body.BatchID, Index: body.BatchIndex, Total: body.BatchTotal}
		var (
			res any
			err error
		)
		switch {
		case body.FilePath != "":
			res, err = d.PushFileWithMeta(r.Context(), body.FilePath, FilePushMeta{
				Mime:            body.Mime,
				Filename:        body.Filename,
				Width:           body.Width,
				Height:          body.Height,
				Duration:        body.Duration,
				ThumbnailBase64: body.ThumbnailBase64,
				Batch:           batch,
			})
		case body.ImagePath != "" || body.ImageBase64 != "":
			var raw []byte
			if body.ImagePath != "" {
				info, statErr := os.Stat(body.ImagePath)
				if statErr != nil || info.IsDir() || info.Size() > 32*1024*1024 {
					http.Error(w, "invalid or oversized image_path", http.StatusBadRequest)
					return
				}
				raw, err = os.ReadFile(body.ImagePath)
				if err != nil {
					http.Error(w, "failed to read image_path: "+err.Error(), http.StatusBadRequest)
					return
				}
			} else {
				raw, err = base64.StdEncoding.DecodeString(body.ImageBase64)
				if err != nil {
					http.Error(w, "invalid image_base64", http.StatusBadRequest)
					return
				}
			}
			prepared, outMime, width, height, prepErr := PrepareImageForSend(raw, body.Mime)
			if prepErr != nil {
				http.Error(w, prepErr.Error(), http.StatusBadRequest)
				return
			}
			res, err = d.PushImageWithBatch(r.Context(), prepared, outMime, body.Filename, width, height, batch)
		case body.Text != "":
			res, err = d.PushText(r.Context(), body.Text)
		default:
			res, err = d.PushClipboard(r.Context())
		}
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("POST /push-batch", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Paths []string `json:"paths"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		res, err := d.PushBatch(r.Context(), body.Paths)
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("POST /pull", func(w http.ResponseWriter, r *http.Request) {
		payload, route, err := d.PullLatest(r.Context())
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		if payload == nil {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		writeJSON(w, map[string]any{"payload": payload, "route": route})
	})
	mux.HandleFunc("GET /guest", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, d.ListGuests())
	})
	mux.HandleFunc("DELETE /guest/{channel_id}", func(w http.ResponseWriter, r *http.Request) {
		chID := r.PathValue("channel_id")
		if err := d.CloseGuest(r.Context(), chID); err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, map[string]any{"ok": true, "channel_id": chID})
	})
	mux.HandleFunc("POST /guest", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Mode       string `json:"mode"`
			TTLSeconds int    `json:"ttl_seconds"`
			Text       string `json:"text"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		res, err := d.CreateGuest(rootCtx, req.Mode, req.TTLSeconds, req.Text)
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("GET /recent", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, d.Recent())
	})
	mux.HandleFunc("DELETE /recent", func(w http.ResponseWriter, r *http.Request) {
		if err := d.ClearRecent(r.Context()); err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, map[string]any{"ok": true})
	})
	mux.HandleFunc("DELETE /recent/{id}", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		if err := d.DeleteRecent(r.Context(), id); err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, map[string]any{"ok": true, "id": id})
	})
	mux.HandleFunc("POST /sync", func(w http.ResponseWriter, r *http.Request) {
		n, err := d.SyncHistory(r.Context())
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, map[string]any{"ok": true, "merged": n})
	})
	mux.HandleFunc("POST /groups", func(w http.ResponseWriter, r *http.Request) {
		var req GroupCreateRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil && !errors.Is(err, io.EOF) {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		st, err := d.CreateOrJoinGroup(req)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("POST /groups/{id}/activate", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		st, err := d.SwitchGroup(id)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("DELETE /groups/{id}", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		st, err := d.DeleteGroup(id)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, st)
	})
	mux.HandleFunc("GET /recent/{id}/media", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		raw, mime, _, err := d.RecentMedia(id)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", mime)
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write(raw)
	})
	mux.HandleFunc("POST /recent/{id}/download", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		savedPath, byteSize, err := d.DownloadRecentBlob(r.Context(), id)
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, map[string]any{
			"ok":         true,
			"id":         id,
			"saved_path": savedPath,
			"byte_size":  byteSize,
		})
	})
	mux.HandleFunc("POST /recent/{id}/write", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		if err := d.WriteRecentContext(r.Context(), id); err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, map[string]any{"ok": true, "id": id})
	})
	mux.HandleFunc("POST /recent/batch/{batch_id}/save", func(w http.ResponseWriter, r *http.Request) {
		batchID := r.PathValue("batch_id")
		var body struct {
			Dir string `json:"dir"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil && !errors.Is(err, io.EOF) {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		res, err := d.SaveBatch(r.Context(), batchID, body.Dir)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("POST /recent/batch/{batch_id}/write", func(w http.ResponseWriter, r *http.Request) {
		batchID := r.PathValue("batch_id")
		paths, err := d.WriteBatchToClipboardContext(r.Context(), batchID)
		if err != nil {
			writeErr(w, err, http.StatusInternalServerError)
			return
		}
		writeJSON(w, map[string]any{"ok": true, "batch_id": batchID, "paths": paths})
	})
	mux.HandleFunc("POST /recent/{id}/rebroadcast", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		res, err := d.RebroadcastRecent(r.Context(), id)
		if err != nil {
			writeErr(w, err, http.StatusBadGateway)
			return
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("GET /events", func(w http.ResponseWriter, r *http.Request) {
		flusher, ok := w.(http.Flusher)
		if !ok {
			http.Error(w, "streaming unsupported", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("Cache-Control", "no-cache")
		w.Header().Set("Connection", "keep-alive")
		flusher.Flush()

		ch := make(chan Event, 16)
		d.sseMu.Lock()
		d.sseSubs[ch] = struct{}{}
		d.sseMu.Unlock()
		defer func() {
			d.sseMu.Lock()
			delete(d.sseSubs, ch)
			d.sseMu.Unlock()
		}()

		for {
			select {
			case <-r.Context().Done():
				return
			case ev := <-ch:
				raw, _ := json.Marshal(ev)
				_, _ = fmt.Fprintf(w, "data: %s\n\n", raw)
				flusher.Flush()
			}
		}
	})
	return mux
}
