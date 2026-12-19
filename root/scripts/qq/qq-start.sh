#!/bin/bash

# QQ reports its text caret to AT-SPI only with renderer accessibility on, which SELKIES_ATSPI_CARET needs.
flags=(--no-sandbox)
if [ "${SELKIES_ATSPI_CARET:-false}" = "true" ]; then flags+=(--force-renderer-accessibility); fi
exec /usr/bin/qq "${flags[@]}" "$@"
