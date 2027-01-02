package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
)

const (
	defaultGitReadTimeout        = 10 * time.Second
	maxGitReadTimeout            = 30 * time.Second
	defaultGitReadMaxOutputBytes = 1024 * 1024
	maxGitReadMaxOutputBytes     = 4 * 1024 * 1024
	defaultGitReadMaxStderrBytes = 16 * 1024
	maxGitReadRefLen             = 256
	maxGitReadPathLen            = 1024
	maxGitReadCwdLen             = 4096
	maxGitLogLimit               = 200
	maxGitLogSkip                = 100000

	gitReadErrorInvalidConfig = "invalid_config"
	gitReadErrorBridgeMissing = "bridge_not_found"
	gitReadErrorDisallowed    = "command_not_allowed"
	gitReadErrorTimeout       = "timeout"
	gitReadErrorExecFailed    = "exec_failed"
)

type sshGitReadRequest struct {
	BridgeID       string   `json:"bridgeId"`
	Cwd            string   `json:"cwd"`
	Args           []string `json:"args"`
	TimeoutMs      int      `json:"timeoutMs,omitempty"`
	MaxOutputBytes int      `json:"maxOutputBytes,omitempty"`
}

type sshGitReadResponse struct {
	OK        bool   `json:"ok"`
	Error     string `json:"error,omitempty"`
	ErrorCode string `json:"errorCode,omitempty"`
	Stdout    string `json:"stdout,omitempty"`
	Stderr    string `json:"stderr,omitempty"`
	ExitCode  int    `json:"exitCode"`
	Truncated bool   `json:"truncated,omitempty"`
}

func isSafeGitRef(ref string) bool {
	if len(ref) == 0 || len(ref) > maxGitReadRefLen {
		return false
	}
	if ref[0] == '-' || ref[0] == '/' || ref[0] == '.' {
		return false
	}
	if ref[len(ref)-1] == '/' || ref[len(ref)-1] == '.' || strings.HasSuffix(ref, ".lock") {
		return false
	}
	if strings.Contains(ref, "..") || strings.Contains(ref, "//") || strings.Contains(ref, "/.") {
		return false
	}
	for i := 0; i < len(ref); i++ {
		c := ref[i]
		isAlphaNum := (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
		if isAlphaNum || c == '/' || c == '_' || c == '.' || c == '-' || c == '+' {
			continue
		}
		return false
	}
	return true
}

func isFullGitOID(oid string) bool {
	if len(oid) != 40 && len(oid) != 64 {
		return false
	}
	for i := 0; i < len(oid); i++ {
		c := oid[i]
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
		if !isHex {
			return false
		}
	}
	return true
}

func isSafeGitPath(p string) bool {
	if len(p) == 0 || len(p) > maxGitReadPathLen {
		return false
	}
	if p[0] == '-' || p[0] == '/' {
		return false
	}
	if strings.ContainsAny(p, "\x00\r\n\\") {
		return false
	}
	for _, seg := range strings.Split(p, "/") {
		if seg == ".." {
			return false
		}
	}
	return true
}

func isSafeGitCwd(cwd string) bool {
	if len(cwd) == 0 || len(cwd) > maxGitReadCwdLen {
		return false
	}
	if cwd[0] != '/' {
		return false
	}
	return !strings.ContainsAny(cwd, "\x00\r\n")
}

func isSafeGitFormat(fmtStr string) bool {
	if len(fmtStr) == 0 || len(fmtStr) > 128 {
		return false
	}
	for i := 0; i < len(fmtStr); i++ {
		c := fmtStr[i]
		isAlphaNum := (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
		if isAlphaNum || c == '%' {
			continue
		}
		return false
	}
	return true
}

func shellQuotePOSIX(s string) string {
	return "'" + strings.ReplaceAll(s, "'", "'\\''") + "'"
}

func parsePositiveBoundedInt(raw string, minVal int, maxVal int) bool {
	if len(raw) == 0 {
		return false
	}
	n, err := strconv.Atoi(raw)
	if err != nil {
		return false
	}
	return n >= minVal && n <= maxVal
}

func validateSafeGitPaths(paths []string) error {
	if len(paths) == 0 {
		return errors.New("expected at least one path after --")
	}
	for _, p := range paths {
		if !isSafeGitPath(p) {
			return fmt.Errorf("unsafe git path: %q", p)
		}
	}
	return nil
}

func isSafeDiffRefSpec(arg string) bool {
	if isFullGitOID(arg) || isSafeGitRef(arg) {
		return true
	}
	parts := strings.Split(arg, "...")
	if len(parts) != 2 {
		return false
	}
	return (isFullGitOID(parts[0]) || isSafeGitRef(parts[0])) &&
		(isFullGitOID(parts[1]) || isSafeGitRef(parts[1]))
}

func validateGitStatusArgs(args []string) error {
	if len(args) == 1 && args[0] == "--porcelain=v2" {
		return nil
	}
	if len(args) == 2 && args[0] == "--porcelain=v2" && args[1] == "--branch" {
		return nil
	}
	return errors.New("status only allows --porcelain=v2 [--branch]")
}

func validateGitDiffArgs(args []string) error {
	afterDashDash := false
	positional := 0
	for i, arg := range args {
		if afterDashDash {
			return validateSafeGitPaths(args[i:])
		}
		if arg == "--" {
			afterDashDash = true
			if i == len(args)-1 {
				return errors.New("expected at least one path after --")
			}
			continue
		}
		switch arg {
		case "--cached", "--staged", "--numstat", "--stat", "--name-only", "--name-status", "-M", "--no-color", "--no-ext-diff", "--no-textconv":
			continue
		}
		if strings.HasPrefix(arg, "-") {
			return fmt.Errorf("disallowed diff flag: %q", arg)
		}
		if positional >= 2 {
			return errors.New("diff accepts at most two ref arguments")
		}
		if !isSafeDiffRefSpec(arg) {
			return fmt.Errorf("unsafe diff ref: %q", arg)
		}
		positional++
	}
	return nil
}

func validateGitLogArgs(args []string) error {
	afterDashDash := false
	hasRef := false
	for i := 0; i < len(args); i++ {
		arg := args[i]
		if afterDashDash {
			return validateSafeGitPaths(args[i:])
		}
		if arg == "--" {
			afterDashDash = true
			if i == len(args)-1 {
				return errors.New("expected at least one path after --")
			}
			continue
		}
		switch arg {
		case "--shortstat", "--oneline", "--no-merges", "--no-color":
			continue
		case "-n":
			if i+1 >= len(args) || !parsePositiveBoundedInt(args[i+1], 1, maxGitLogLimit) {
				return errors.New("invalid -n limit for git log")
			}
			i++
			continue
		}
		if strings.HasPrefix(arg, "-n") {
			if !parsePositiveBoundedInt(arg[2:], 1, maxGitLogLimit) {
				return fmt.Errorf("invalid log limit: %q", arg)
			}
			continue
		}
		if strings.HasPrefix(arg, "--max-count=") {
			if !parsePositiveBoundedInt(strings.TrimPrefix(arg, "--max-count="), 1, maxGitLogLimit) {
				return fmt.Errorf("invalid log max-count: %q", arg)
			}
			continue
		}
		if strings.HasPrefix(arg, "--skip=") {
			if !parsePositiveBoundedInt(strings.TrimPrefix(arg, "--skip="), 0, maxGitLogSkip) {
				return fmt.Errorf("invalid log skip: %q", arg)
			}
			continue
		}
		if strings.HasPrefix(arg, "--format=") {
			if !isSafeGitFormat(strings.TrimPrefix(arg, "--format=")) {
				return errors.New("unsafe git log format")
			}
			continue
		}
		if strings.HasPrefix(arg, "-") {
			return fmt.Errorf("disallowed log flag: %q", arg)
		}
		if hasRef || !isSafeGitRef(arg) {
			return fmt.Errorf("unsafe log ref: %q", arg)
		}
		hasRef = true
	}
	return nil
}

func validateGitBranchArgs(args []string) error {
	for _, arg := range args {
		switch arg {
		case "--list", "--all", "-a", "-r", "--remotes", "--show-current", "--no-color", "--format=%(refname:short)":
			continue
		default:
			// Reject positional args too so `git branch <name>` can never create a branch.
			return fmt.Errorf("disallowed branch argument: %q", arg)
		}
	}
	return nil
}

func validateGitForEachRefArgs(args []string) error {
	if len(args) == 1 && args[0] == "refs/heads" {
		return nil
	}
	if len(args) == 2 && args[0] == "--format=%(refname:short)" &&
		(args[1] == "refs/heads" || args[1] == "refs/remotes" || args[1] == "refs/tags") {
		return nil
	}
	return errors.New("for-each-ref only allows safe read-only ref listings")
}

func validateGitRemoteArgs(args []string) error {
	if len(args) == 2 && args[0] == "get-url" && args[1] == "origin" {
		return nil
	}
	return errors.New("remote only allows: get-url origin")
}

func validateGitRevParseArgs(args []string) error {
	if len(args) == 1 && args[0] == "--show-toplevel" {
		return nil
	}
	if len(args) == 2 && args[0] == "--abbrev-ref" && args[1] == "HEAD" {
		return nil
	}
	if len(args) == 1 && (isFullGitOID(args[0]) || isSafeGitRef(args[0])) {
		return nil
	}
	return errors.New("rev-parse only allows --show-toplevel, --abbrev-ref HEAD, or a safe ref")
}

func validateGitMergeBaseArgs(args []string) error {
	if len(args) != 2 {
		return errors.New("merge-base requires exactly two safe refs")
	}
	for _, arg := range args {
		if !isFullGitOID(arg) && !isSafeGitRef(arg) {
			return fmt.Errorf("unsafe merge-base ref: %q", arg)
		}
	}
	return nil
}

func validateGitDiffTreeArgs(args []string) error {
	oidCount := 0
	for _, arg := range args {
		switch arg {
		case "--no-commit-id", "--numstat", "--name-only", "--name-status", "-M", "-r", "--no-color":
			continue
		}
		if strings.HasPrefix(arg, "-") {
			return fmt.Errorf("disallowed diff-tree flag: %q", arg)
		}
		if oidCount > 0 || !isFullGitOID(arg) {
			return fmt.Errorf("diff-tree requires a single full object id, got %q", arg)
		}
		oidCount++
	}
	if oidCount != 1 {
		return errors.New("diff-tree requires a full object id")
	}
	return nil
}

func validateGitShowArgs(args []string) error {
	afterDashDash := false
	oidCount := 0
	for i, arg := range args {
		if afterDashDash {
			return validateSafeGitPaths(args[i:])
		}
		if arg == "--" {
			afterDashDash = true
			if i == len(args)-1 {
				return errors.New("expected at least one path after --")
			}
			continue
		}
		switch arg {
		case "--format=", "--no-color", "--no-ext-diff", "--no-textconv":
			continue
		}
		if strings.HasPrefix(arg, "-") {
			return fmt.Errorf("disallowed show flag: %q", arg)
		}
		if oidCount > 0 || !isFullGitOID(arg) {
			return fmt.Errorf("show requires a single full object id, got %q", arg)
		}
		oidCount++
	}
	if oidCount != 1 {
		return errors.New("show requires a full object id")
	}
	return nil
}

func validateReadOnlyGitArgs(rawArgs []string) ([]string, error) {
	if len(rawArgs) == 0 {
		return nil, errors.New("git arguments are required")
	}
	args := rawArgs
	if args[0] == "git" {
		args = args[1:]
	}
	if len(args) == 0 {
		return nil, errors.New("git subcommand is required")
	}
	for _, a := range args {
		if strings.ContainsAny(a, "\x00\r\n") {
			return nil, errors.New("git argument contains control characters")
		}
	}

	sub := args[0]
	rest := args[1:]
	var err error
	switch sub {
	case "status":
		err = validateGitStatusArgs(rest)
	case "diff":
		err = validateGitDiffArgs(rest)
	case "log":
		err = validateGitLogArgs(rest)
	case "branch":
		err = validateGitBranchArgs(rest)
	case "for-each-ref":
		err = validateGitForEachRefArgs(rest)
	case "remote":
		err = validateGitRemoteArgs(rest)
	case "rev-parse":
		err = validateGitRevParseArgs(rest)
	case "merge-base":
		err = validateGitMergeBaseArgs(rest)
	case "diff-tree":
		err = validateGitDiffTreeArgs(rest)
	case "show":
		err = validateGitShowArgs(rest)
	default:
		return nil, fmt.Errorf("disallowed git subcommand: %q", sub)
	}
	if err != nil {
		return nil, err
	}
	return args, nil
}

func buildSafeGitSSHCommand(cwd string, rawArgs []string) (string, error) {
	cleanCwd := strings.TrimSpace(cwd)
	if !isSafeGitCwd(cleanCwd) {
		return "", errors.New("cwd must be an absolute path without control characters")
	}
	args, err := validateReadOnlyGitArgs(rawArgs)
	if err != nil {
		return "", err
	}

	parts := make([]string, 0, len(args)+2)
	parts = append(parts, "GIT_PAGER=cat", "GIT_TERMINAL_PROMPT=0", "git", "--no-pager")
	for _, a := range args {
		parts = append(parts, shellQuotePOSIX(a))
	}
	return "cd -- " + shellQuotePOSIX(cleanCwd) + " && " + strings.Join(parts, " "), nil
}

type cappedOutputWriter struct {
	mu        sync.Mutex
	max       int
	buf       bytes.Buffer
	truncated bool
	onLimit   func()
}

func (w *cappedOutputWriter) Write(p []byte) (int, error) {
	w.mu.Lock()
	remaining := w.max - w.buf.Len()
	hitLimit := false
	if remaining <= 0 {
		if !w.truncated {
			w.truncated = true
			hitLimit = true
		}
		w.mu.Unlock()
		if hitLimit && w.onLimit != nil {
			w.onLimit()
		}
		return len(p), nil
	}
	if len(p) > remaining {
		_, _ = w.buf.Write(p[:remaining])
		if !w.truncated {
			w.truncated = true
			hitLimit = true
		}
	} else {
		_, _ = w.buf.Write(p)
	}
	w.mu.Unlock()
	if hitLimit && w.onLimit != nil {
		w.onLimit()
	}
	return len(p), nil
}

func (w *cappedOutputWriter) snapshot() (string, bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.buf.String(), w.truncated
}

func normalizeGitReadLimits(timeoutMs int, maxOutputBytes int) (time.Duration, int) {
	timeout := defaultGitReadTimeout
	if timeoutMs > 0 {
		timeout = time.Duration(timeoutMs) * time.Millisecond
		if timeout > maxGitReadTimeout {
			timeout = maxGitReadTimeout
		}
	}
	maxOut := defaultGitReadMaxOutputBytes
	if maxOutputBytes > 0 {
		maxOut = maxOutputBytes
		if maxOut > maxGitReadMaxOutputBytes {
			maxOut = maxGitReadMaxOutputBytes
		}
	}
	return timeout, maxOut
}

func runSSHReadOnlyGit(
	ctx context.Context,
	client *ssh.Client,
	cmd string,
	timeout time.Duration,
	maxOutputBytes int,
) sshGitReadResponse {
	if client == nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorBridgeMissing,
			Error:     "ssh client is unavailable",
		}
	}
	runCtx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	session, err := client.NewSession()
	if err != nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorExecFailed,
			Error:     "open ssh git session: " + err.Error(),
		}
	}

	var closeOnce sync.Once
	closeSession := func() {
		closeOnce.Do(func() {
			_ = session.Close()
		})
	}
	defer closeSession()

	stdoutBuf := &cappedOutputWriter{
		max: maxOutputBytes,
		onLimit: func() {
			closeSession()
		},
	}
	stderrBuf := &cappedOutputWriter{max: defaultGitReadMaxStderrBytes}
	session.Stdout = stdoutBuf
	session.Stderr = stderrBuf

	done := make(chan error, 1)
	go func() {
		done <- session.Run(cmd)
	}()

	select {
	case err = <-done:
		stdout, truncated := stdoutBuf.snapshot()
		stderr, _ := stderrBuf.snapshot()
		if truncated {
			return sshGitReadResponse{
				OK:        true,
				Stdout:    stdout,
				Stderr:    stderr,
				ExitCode:  0,
				Truncated: true,
			}
		}
		if err == nil {
			return sshGitReadResponse{
				OK:       true,
				Stdout:   stdout,
				Stderr:   stderr,
				ExitCode: 0,
			}
		}
		var exitErr *ssh.ExitError
		if errors.As(err, &exitErr) {
			return sshGitReadResponse{
				OK:       true,
				Stdout:   stdout,
				Stderr:   stderr,
				ExitCode: exitErr.ExitStatus(),
			}
		}
		if errors.Is(err, io.EOF) {
			return sshGitReadResponse{
				OK:       true,
				Stdout:   stdout,
				Stderr:   stderr,
				ExitCode: 0,
			}
		}
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorExecFailed,
			Stdout:    stdout,
			Stderr:    stderr,
			Error:     "ssh git command failed: " + err.Error(),
		}
	case <-runCtx.Done():
		closeSession()
		stdout, truncated := stdoutBuf.snapshot()
		stderr, _ := stderrBuf.snapshot()
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorTimeout,
			Stdout:    stdout,
			Stderr:    stderr,
			Truncated: truncated,
			Error:     "ssh git command timed out",
		}
	}
}

func executeSSHGitRead(m *sshBridgeManager, req sshGitReadRequest) sshGitReadResponse {
	bridgeID := strings.TrimSpace(req.BridgeID)
	if bridgeID == "" {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorInvalidConfig,
			Error:     "bridgeId is required",
		}
	}
	cmd, err := buildSafeGitSSHCommand(req.Cwd, req.Args)
	if err != nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorDisallowed,
			Error:     err.Error(),
		}
	}
	timeout, maxOut := normalizeGitReadLimits(req.TimeoutMs, req.MaxOutputBytes)

	m.mu.Lock()
	entry := m.bridges[bridgeID]
	m.mu.Unlock()
	if entry == nil || entry.sshClient == nil || entry.ctx.Err() != nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorBridgeMissing,
			Error:     "ssh bridge is not open",
		}
	}

	return runSSHReadOnlyGit(entry.ctx, entry.sshClient, cmd, timeout, maxOut)
}
