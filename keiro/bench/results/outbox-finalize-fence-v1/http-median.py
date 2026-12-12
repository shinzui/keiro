"""Median latency of 2,000 sequential GET /wf/list requests on one kept-alive
connection, after 200 warm-up requests (plan 362, Concrete Steps). The plan's
snippet uses port 9092; the port is an argument here because another session
held 9092 when the evidence was recorded."""
import http.client
import statistics
import sys
import time

port = int(sys.argv[1])
connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
samples = []
for _ in range(2200):
    started = time.perf_counter()
    connection.request("GET", "/wf/list")
    response = connection.getresponse()
    response.read()
    assert response.status == 200, response.status
    samples.append(time.perf_counter() - started)
print("median_us", round(statistics.median(samples[200:]) * 1e6, 1))
