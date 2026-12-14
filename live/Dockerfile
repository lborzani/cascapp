FROM golang:1.27-alpine AS build
WORKDIR /src
COPY go.mod *.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /live .

# Só o binário: sem shell, sem pacote para atualizar.
FROM scratch
COPY --from=build /live /live
USER 65534
EXPOSE 7777/udp
ENTRYPOINT ["/live"]
