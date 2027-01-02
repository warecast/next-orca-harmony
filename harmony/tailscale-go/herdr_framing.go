package main

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"time"
)

const (
	herdrFrameHeaderBytes  = 9
	herdrMaxPayloadBytes   = 16 * 1024 * 1024 // 16 MiB per herdr-core protocol spec
	herdrMaxHelloLineBytes = 1 * 1024 * 1024  // 1 MiB safety cap for hello JSON reply

	herdrKindData           uint8 = 0
	herdrKindCredit         uint8 = 1
	herdrKindClose          uint8 = 2
	herdrKindResize         uint8 = 3
	herdrKindFocus          uint8 = 4
	herdrKindFacts          uint8 = 5
	herdrKindAutomaticInput uint8 = 6
	herdrKindSizeControl    uint8 = 7

	herdrProtocolGeneration = 1
	herdrHelloRequestLine   = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"hello\",\"params\":{\"generation\":1,\"framed\":true}}\n"
)

var (
	errHerdrFrameTooShort = errors.New("herdr frame shorter than 9-byte header")
	errHerdrPayloadLimit  = errors.New("herdr frame payload exceeds 16 MiB limit")
	errHerdrLengthInvalid = errors.New("herdr frame length does not match header")
	errHerdrHelloLineCap  = errors.New("herdr hello reply exceeded 1 MiB limit")
	errHerdrHelloTimeout  = errors.New("herdr hello handshake timed out (check remote shell init / hc connect)")
)

type herdrFrame struct {
	Channel uint32
	Kind    uint8
	Payload []byte
}

func encodeHerdrFrame(f herdrFrame) ([]byte, error) {
	if len(f.Payload) > herdrMaxPayloadBytes {
		return nil, fmt.Errorf("%w: %d", errHerdrPayloadLimit, len(f.Payload))
	}
	buf := make([]byte, herdrFrameHeaderBytes+len(f.Payload))
	binary.LittleEndian.PutUint32(buf[0:4], f.Channel)
	buf[4] = f.Kind
	binary.LittleEndian.PutUint32(buf[5:9], uint32(len(f.Payload)))
	copy(buf[herdrFrameHeaderBytes:], f.Payload)
	return buf, nil
}

func decodeHerdrFrameBytes(raw []byte) (herdrFrame, error) {
	if len(raw) < herdrFrameHeaderBytes {
		return herdrFrame{}, fmt.Errorf("%w: %d", errHerdrFrameTooShort, len(raw))
	}
	channel := binary.LittleEndian.Uint32(raw[0:4])
	kind := raw[4]
	length := binary.LittleEndian.Uint32(raw[5:9])
	if length > herdrMaxPayloadBytes {
		return herdrFrame{}, fmt.Errorf("%w: %d", errHerdrPayloadLimit, length)
	}
	if uint64(len(raw)) != uint64(herdrFrameHeaderBytes)+uint64(length) {
		return herdrFrame{}, fmt.Errorf("%w: got %d want %d", errHerdrLengthInvalid, len(raw), herdrFrameHeaderBytes+int(length))
	}
	return herdrFrame{
		Channel: channel,
		Kind:    kind,
		Payload: raw[herdrFrameHeaderBytes:],
	}, nil
}

func readHerdrFrame(r io.Reader) ([]byte, error) {
	var hdr [herdrFrameHeaderBytes]byte
	if _, err := io.ReadFull(r, hdr[:]); err != nil {
		return nil, err
	}
	length := binary.LittleEndian.Uint32(hdr[5:9])
	if length > herdrMaxPayloadBytes {
		return nil, fmt.Errorf("%w: %d", errHerdrPayloadLimit, length)
	}
	raw := make([]byte, herdrFrameHeaderBytes+int(length))
	copy(raw[0:herdrFrameHeaderBytes], hdr[:])
	if length > 0 {
		if _, err := io.ReadFull(r, raw[herdrFrameHeaderBytes:]); err != nil {
			return nil, err
		}
	}
	return raw, nil
}

func readLineLimited(r *bufio.Reader, maxBytes int) ([]byte, error) {
	var out []byte
	for {
		frag, err := r.ReadSlice('\n')
		if len(out)+len(frag) > maxBytes {
			return nil, errHerdrHelloLineCap
		}
		out = append(out, frag...)
		if err == nil {
			return bytes.TrimRight(out, "\r\n"), nil
		}
		if errors.Is(err, bufio.ErrBufferFull) {
			continue
		}
		return nil, err
	}
}

type herdrRPCError struct {
	Code    int             `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data,omitempty"`
}

func (e *herdrRPCError) Error() string {
	if e.Message != "" {
		return fmt.Sprintf("herdr rpc error %d: %s", e.Code, e.Message)
	}
	return fmt.Sprintf("herdr rpc error %d", e.Code)
}

type herdrHelloEnvelope struct {
	Result json.RawMessage `json:"result"`
	Error  *herdrRPCError  `json:"error"`
}

type herdrHelloFields struct {
	Framed     bool `json:"framed"`
	Generation int  `json:"generation"`
}

// performHerdrHello negotiates framed mode over the plain-text NDJSON handshake.
// Callers must continue reading all subsequent binary frames from the same r.
func performHerdrHello(w io.Writer, r *bufio.Reader, timeout time.Duration) (json.RawMessage, error) {
	if timeout <= 0 {
		timeout = 10 * time.Second
	}

	if _, err := io.WriteString(w, herdrHelloRequestLine); err != nil {
		return nil, fmt.Errorf("write hello: %w", err)
	}

	type helloOutcome struct {
		result json.RawMessage
		err    error
	}
	ch := make(chan helloOutcome, 1)
	go func() {
		line, err := readLineLimited(r, herdrMaxHelloLineBytes)
		if err != nil {
			ch <- helloOutcome{err: fmt.Errorf("read hello reply: %w", err)}
			return
		}
		var env herdrHelloEnvelope
		if err := json.Unmarshal(line, &env); err != nil {
			ch <- helloOutcome{err: fmt.Errorf("parse hello reply: %w", err)}
			return
		}
		if env.Error != nil {
			ch <- helloOutcome{err: env.Error}
			return
		}
		if len(env.Result) == 0 {
			ch <- helloOutcome{err: errors.New("hello reply missing result")}
			return
		}
		var fields herdrHelloFields
		if err := json.Unmarshal(env.Result, &fields); err != nil {
			ch <- helloOutcome{err: fmt.Errorf("parse hello result: %w", err)}
			return
		}
		if !fields.Framed {
			ch <- helloOutcome{err: errors.New("herdr-core did not enter framed mode")}
			return
		}
		if fields.Generation != herdrProtocolGeneration {
			ch <- helloOutcome{err: fmt.Errorf("unsupported herdr-core protocol generation: %d", fields.Generation)}
			return
		}
		ch <- helloOutcome{result: env.Result}
	}()

	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case out := <-ch:
		return out.result, out.err
	case <-timer.C:
		return nil, errHerdrHelloTimeout
	}
}
