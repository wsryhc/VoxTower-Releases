package main

import (
	"errors"
	"os"
	"runtime"
	"syscall"
	"testing"
	"time"
)

// On Windows a recently replaced snapshot may still be delete-pending.
// testing.TempDir retries ACCESS_DENIED but not ERROR_DIR_NOT_EMPTY (145).
// Retry only this test's own directory. TempDir still performs its final check.
func stationTestDir(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	if runtime.GOOS == "windows" {
		t.Cleanup(func() {
			for i := 0; i < 10; i++ {
				if err := os.RemoveAll(dir); !errors.Is(err, syscall.Errno(145)) {
					return
				}
				time.Sleep(25 * time.Millisecond)
			}
		})
	}
	return dir
}
