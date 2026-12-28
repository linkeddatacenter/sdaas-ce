##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###
FROM ubuntu:26.04

LABEL authors="enrico@linkeddata.center"

RUN apt-get update && \
	apt-get install -y --no-install-recommends \
		curl \
		gettext-base \
		ca-certificates \
		raptor2-utils \
		jq \
		csvtool \
		libxml2-utils

# Install the latest stable uv with a uv-managed Python runtime
RUN curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh && \
	UV_PYTHON_INSTALL_DIR=/opt/python UV_PYTHON_BIN_DIR=/usr/local/bin uv python install && \
	PYTHON_BIN="$(UV_PYTHON_INSTALL_DIR=/opt/python uv python find)" && \
	PYTHON_DIR="$(dirname "$PYTHON_BIN")" && \
	ln -sf "$PYTHON_BIN" /usr/local/bin/python && \
	ln -sf "$PYTHON_BIN" /usr/local/bin/python3 && \
	ln -sf "$PYTHON_DIR/pip" /usr/local/bin/pip && \
	ln -sf "$PYTHON_DIR/pip3" /usr/local/bin/pip3


###### Mandatory configuration variables
ENV SDAAS_INSTALL_DIR=/opt/sdaas
ENV SDAAS_ETC="/etc/sdaas"
ENV SDAAS_REFERENCE_DOC="https://linkeddata.center/sdaas"
ENV SDAAS_VERSION="4.3.0"
ENV SDAAS_APPLICATION_ID="Community Edition"
ENV UV_PYTHON_INSTALL_DIR=/opt/python
ENV UV_CACHE_DIR=/tmp/uv-cache

COPY modules "$SDAAS_INSTALL_DIR"
COPY bin/sdaas /usr/bin/sdaas
COPY etc/sdaas "${SDAAS_ETC}"
RUN chmod -R 0755 /usr/bin/sdaas


# Create  an user and a workspace
ENV SDAAS_WORKSPACE=/workspace
RUN useradd -m -d "${SDAAS_WORKSPACE}/" -s /bin/bash -g users -u 1001 sdaas && \
	chown -R sdaas:users /opt/python


ARG MODE=test
RUN if [ "$MODE" = "test" ]; then \
	apt-get install -y bats; \
fi

USER sdaas
WORKDIR "${SDAAS_WORKSPACE}"

## Variables affecting program execution
ENV SD_LOG_PRIORITY=7


ENTRYPOINT ["/usr/bin/sdaas"]
