# Cold Storage Retrieval Runner

Bulk-restores archives from cold storage across many tenants, survives the transient failures that make those restores painful, and shows you where every tenant stands.

![Bash](https://img.shields.io/badge/bash-5.0%2B-green)
![ShellCheck](https://img.shields.io/badge/shellcheck-clean-brightgreen)
![License](https://img.shields.io/badge/license-MIT-green)

---

## The problem

Restoring from a cold storage tier is not a request that either succeeds or fails. It is a long-running job that gets throttled, times out, hits an expired presigned URL, or dies on a network blip somewhere in hour three. Run it across dozens of tenants and babysitting it becomes the job.

The restore tool itself is usually fine. What is missing around it is the operational layer: retry until it genuinely works, keep the evidence, and make progress visible without SSHing in to count files.

That is all this is. It wraps whatever restore command you already have.

## What it does

- **Retries with patience.** Up to 50 attempts per tenant with a fixed backoff, because these failures are transient and a job that dies at 90% should not mean starting over.
- **Runs tenants sequentially** so a bulk restore does not saturate the link or trip rate limits.
- **Shows live progress** by sampling the download directory while the job runs, so a multi-hour restore is not a blank screen.
- **Keeps a log per tenant**, so a failure two days later is still diagnosable.
- **Summarises** at the end, and prints a ready-to-paste command to retry only the tenants that failed.
- **Reports status read-only** with `status.sh`, safe to run at any time including mid-restore.

## It wraps your tool, it does not replace it

The runner does not know how to talk to any storage backend. It invokes a command you configure:

```bash
RETRIEVE_CMD="./bin/restore"     # called as: $RETRIEVE_CMD <tenant-id> <manifest-csv>
```

Anything that accepts a tenant id and a manifest works: a Node script, a Python module, an AWS CLI wrapper. The runner supplies the retry loop, the progress reporting and the bookkeeping.

## Setup

```bash
git clone https://github.com/GuillemCortesOvide/cold-storage-retrieval-runner.git
cd cold-storage-retrieval-runner
cp config.example.sh config.sh
$EDITOR config.sh
```

`config.sh` is gitignored, so your paths and command never leave your machine.

Expected layout under `WORK_DIR`:

```
data/manifests/<tenant-id>-archives.csv    one manifest per tenant
data/downloaded/<tenant-id>/               restored archives land here
data/output/<tenant-id>/                   processed output, marks a tenant done
logs/<tenant-id>.log                       written by the runner
```

All four paths are configurable.

## Usage

```bash
./retrieve.sh                                  # list tenants that have a manifest
./retrieve.sh tenant-alpha                     # one tenant
./retrieve.sh tenant-alpha tenant-bravo        # several
./retrieve.sh --file examples/tenants.example.txt
./status.sh                                    # progress across everything
```

### Output

```
--------------------------------------------------
 Tenant  : tenant-alpha
 Archives: 1284   Log: logs/tenant-alpha.log
 Started : Tue Jan 14 09:02:11 UTC 2026
--------------------------------------------------
  Attempt 1/50 - 09:02:11
  [############--------]  61% | 783/1284
```

```
$ ./status.sh
RETRIEVAL STATUS - Tue Jan 14 11:40:02 UTC 2026

DONE     tenant-alpha         1284 files in output
RUNNING  tenant-bravo         [######--------------]  31% | 402/1290
PENDING  tenant-charlie       980 archives
```

## Notes on the implementation

- `set -euo pipefail` throughout, and ShellCheck clean.
- Colour output is disabled automatically when stdout is not a terminal, so piping to a file gives clean text.
- Exits non-zero if any tenant failed, so it composes with cron or CI.
- The tenant list accepts `#` comments and blank lines, so a working file can carry notes about why a tenant is skipped.

## Notes

This is a generic version of a runner I wrote to make bulk cold storage restores unattended rather than babysat. It contains no credentials, endpoints, tenant identifiers or configuration from any environment; the example tenant ids are placeholders.

## License

MIT
