module github.com/perclft/QubitEngine

go 1.27.3

require (
	github.com/perclft/QubitEngine/api v0.0.0-20260208224746-b2f469a30b64
	golang.org/x/sys v0.49.0
	google.golang.org/grpc v1.83.2
)

require (
	golang.org/x/net v0.62.0 // indirect
	golang.org/x/text v0.43.0 // indirect
	google.golang.org/genproto/googleapis/rpc v0.0.0-20260526163538-3dc84a4a5aaa // indirect
	google.golang.org/protobuf v1.36.11 // indirect
)

replace github.com/perclft/QubitEngine/pkg/ipc => ./pkg/ipc
