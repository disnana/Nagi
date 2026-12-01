// The loopback experiment worker talks to OTP over stdin and stdout.
package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"strings"
)

var version string // Set at build time for the v1 and v2 binaries.

func run(input io.Reader, output io.Writer) error {
	held := make(map[string]string)
	reader := bufio.NewScanner(input)
	writer := bufio.NewWriter(output)
	send := func(line string) error {
		if _, err := fmt.Fprintln(writer, line); err != nil {
			return err
		}
		return writer.Flush()
	}
	if err := send("ready " + version); err != nil {
		return err
	}
	for reader.Scan() {
		fields := strings.SplitN(reader.Text(), " ", 4)
		var reply string
		switch {
		case len(fields) == 4 && fields[0] == "run" && fields[2] == "echo":
			reply = "reply " + fields[1] + " " + version + " " + fields[3]
		case len(fields) == 4 && fields[0] == "run" && fields[2] == "hold":
			held[fields[1]] = fields[3]
			reply = "started " + fields[1] + " " + version
		case len(fields) == 2 && fields[0] == "release":
			if payload, ok := held[fields[1]]; ok {
				delete(held, fields[1])
				reply = "reply " + fields[1] + " " + version + " " + payload
			}
		default:
			return fmt.Errorf("bad worker command")
		}
		if reply != "" {
			if err := send(reply); err != nil {
				return err
			}
		}
	}
	return reader.Err()
}

func main() {
	if err := run(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
