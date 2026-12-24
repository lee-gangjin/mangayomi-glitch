import json
import os
from pathlib import Path
import subprocess
import sys
import time

pipeline = sys.argv[1]
root = Path(sys.argv[2]) if len(sys.argv) > 2 else Path.cwd()
host = os.environ.get('GITLAB_HOST', 'codeflation.com')
def api(path, method='GET'):
    return subprocess.check_output(['glab', 'api', '--hostname', host, '--method', method, path], text=True)

jobs = json.loads(api('projects/326/pipelines/' + pipeline + '/jobs?per_page=100'))
current = [j for j in jobs if j.get('artifacts_file', {}).get('size', 0) > 0]
assert {'pages', 'build-ios', 'build-macos', 'build-windows', 'build-android', 'build-linux'} <= {j['name'] for j in current}
assert all(j['status'] == 'success' for j in current)
(root / 'artifact-plan.json').write_text(json.dumps({'keep': [j['id'] for j in current], 'delete': [], 'reason': 'User requested archive preservation'}, indent=2))
for job in current:
    result = json.loads(api('projects/326/jobs/' + str(job['id']) + '/artifacts/keep', 'POST'))
    assert result['artifacts_expire_at'] is None
print('KEPT', [j['id'] for j in current], flush=True)
for attempt in range(5):
    listing = subprocess.run(['glab', 'api', '--hostname', host, '--paginate', 'projects/326/jobs?per_page=100&pagination=keyset&order_by=id&sort=desc'], text=True, capture_output=True)
    if listing.returncode == 0:
        break
    print('LISTING_FAILED', attempt + 1, listing.stderr.strip()[-300:], flush=True)
    time.sleep(60)
else:
    sys.exit('keeps are done, but the full job listing failed 5 times; rerun later for the inventory')
text = listing.stdout
decoder = json.JSONDecoder()
all_jobs = []
while text.strip():
    data, end = decoder.raw_decode(text.lstrip())
    all_jobs.extend(data)
    text = text.lstrip()[end:]
remaining = [j for j in all_jobs if j.get('artifacts_file', {}).get('size', 0) > 0]
before = remaining
(root / 'artifacts-inventory.json').write_text(json.dumps([{k: j.get(k) for k in ['id', 'name', 'ref', 'status', 'artifacts_file', 'artifacts_expire_at']} for j in remaining], indent=2))
assert {j['id'] for j in before + current} <= {j['id'] for j in remaining}
assert all(j['artifacts_expire_at'] is None for j in remaining if j['id'] in {k['id'] for k in current})
(root / 'artifact-result.json').write_text(json.dumps({'scanned': len(all_jobs), 'remaining': [{k: j.get(k) for k in ['id', 'name', 'ref', 'artifacts_expire_at']} for j in remaining]}, indent=2))
print('ARTIFACTS_PRESERVED', len(all_jobs), len(remaining), 'deleted=0')
