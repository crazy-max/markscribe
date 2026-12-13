package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestRSSFeed(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/rss+xml")
		_, _ = io.WriteString(w, `<rss version="2.0"><channel>
			<item><title>First</title><link>https://example.org/first</link>
				<pubDate>Mon, 02 Jan 2006 15:04:05 GMT</pubDate></item>
			<item><title>Undated</title></item>
			<item><title>Third</title></item>
		</channel></rss>`)
	}))
	defer server.Close()

	got := rssFeed(server.URL, 2)
	if len(got) != 2 {
		t.Fatalf("got %d entries, want 2", len(got))
	}
	wantDate := time.Date(2006, time.January, 2, 15, 4, 5, 0, time.UTC)
	if got[0].Title != "First" || got[0].URL != "https://example.org/first" || !got[0].PublishedAt.Equal(wantDate) {
		t.Errorf("unexpected first entry: %+v", got[0])
	}
	if got[1].Title != "Undated" || !got[1].PublishedAt.IsZero() {
		t.Errorf("unexpected undated entry: %+v", got[1])
	}
}
