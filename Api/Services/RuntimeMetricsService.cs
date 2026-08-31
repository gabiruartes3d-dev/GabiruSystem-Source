using System.Diagnostics;

namespace Gabiru.Api.Services;

public sealed class RuntimeMetricsService
{
    private readonly DateTimeOffset startedAt = DateTimeOffset.UtcNow;
    private long requestCount;
    private long completedRequestCount;
    private long serverErrorCount;
    private long activeRequestCount;
    private long totalElapsedMilliseconds;

    public DateTimeOffset StartedAt => startedAt;
    public long RequestCount => Interlocked.Read(ref requestCount);
    public long ServerErrorCount => Interlocked.Read(ref serverErrorCount);
    public long ActiveRequestCount => Interlocked.Read(ref activeRequestCount);

    public double AverageRequestMilliseconds
    {
        get
        {
            var completed = Interlocked.Read(ref completedRequestCount);
            return completed == 0
                ? 0
                : (double)Interlocked.Read(ref totalElapsedMilliseconds) / completed;
        }
    }

    public RequestScope BeginRequest()
    {
        Interlocked.Increment(ref requestCount);
        Interlocked.Increment(ref activeRequestCount);
        return new RequestScope(this);
    }

    public sealed class RequestScope : IDisposable
    {
        private readonly RuntimeMetricsService metrics;
        private readonly Stopwatch stopwatch = Stopwatch.StartNew();
        private int statusCode = StatusCodes.Status200OK;
        private bool failed;

        internal RequestScope(RuntimeMetricsService metrics)
        {
            this.metrics = metrics;
        }

        public void Complete(int responseStatusCode) => statusCode = responseStatusCode;
        public void Fail() => failed = true;

        public void Dispose()
        {
            stopwatch.Stop();
            Interlocked.Decrement(ref metrics.activeRequestCount);
            Interlocked.Increment(ref metrics.completedRequestCount);
            Interlocked.Add(ref metrics.totalElapsedMilliseconds, (long)stopwatch.Elapsed.TotalMilliseconds);
            if (failed || statusCode >= StatusCodes.Status500InternalServerError)
                Interlocked.Increment(ref metrics.serverErrorCount);
        }
    }
}
