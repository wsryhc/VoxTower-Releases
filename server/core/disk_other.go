//go:build !linux && !windows

package main

func diskFree(dir string) int64 { return -1 }
