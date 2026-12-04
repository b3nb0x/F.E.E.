# F.E.E. – schlanker MCP-Server (Streamable HTTP) · nur Python-Standardbibliothek
FROM python:3.12-alpine
WORKDIR /app
COPY AGENTS.md plugin.json ./
COPY mcp ./mcp
COPY skills ./skills
COPY agents ./agents
COPY commands ./commands
COPY knowledge ./knowledge
COPY security ./security
COPY memory/instincts.md ./memory/
COPY memory/mmandate/vorlage-*.md ./memory/mmandate/
# Mandate liegen im Volume, nie im Abbild
ENV FEE_MANDATE_DIR=/daten/mandate PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN mkdir -p /daten && chown 1000:1000 /daten
USER 1000:1000
VOLUME /daten
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s CMD python3 -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=3)"
CMD ["python3", "mcp/fee_mcp.py", "--http", "0.0.0.0:8080"]
