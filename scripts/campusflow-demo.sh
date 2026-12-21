#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f gradlew && -f compose.yaml && -f docs/openapi.json ]] || { echo 'Place this script in backend/scripts/ after Docker and OpenAPI setup.' >&2; exit 1; }
case "${1:---setup}" in
  --setup|--seed|--refresh) ;;
  *) echo 'Usage: scripts/campusflow-demo.sh [--setup | --seed | --refresh STATE_FILE]' >&2; exit 1;;
esac
command -v python3 >/dev/null || { echo 'Python 3 required.' >&2; exit 1; }
if [[ "${1:---setup}" == --setup ]]; then
  [[ $# -le 1 ]] || exit 2
  mkdir -p docs
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  cat > "$tmp" <<'MD'
# CampusFlow backend — handover and demonstration

CampusFlow provides facility discovery, occupancy reporting and history, device
management, user accounts, commands, environmental readings, schedules, favorites,
statistics, historical-average predictions and in-app notifications. It is a
Spring Boot / Java 25 modular monolith, using Gradle, JPA, MariaDB 11.8 and Flyway.

## Start from a clean checkout

Install Docker Engine with Compose v2 and Buildx, Git and Python 3. Use a user
with access to the Docker daemon. Run all commands from `backend/` (or the
standalone backend repository root). Port 8080 must be free.

```bash
bash scripts/campusflow-docker.sh --verify
```

This provisions a private `.env.docker`, runs the isolated MariaDB test suite,
builds the application image and starts the backend and its database. It does
not require a native Java or MariaDB installation. Allow outbound access for
Docker images and Gradle dependencies. Keep `.env.docker` out of Git.

```bash
curl -fsS http://127.0.0.1:8080/actuator/health
docker compose --env-file .env.docker -p campusflow-backend ps
```

If no administrator account exists in this Docker database:

```bash
bash scripts/campusflow-docker.sh --bootstrap-admin
```

Choose a new private email/password (minimum 12 characters). The bootstrap
container does not publish an additional host port. Stop it with Ctrl+C once
startup is complete. An already existing administrator is not reset by this
command. The regular backend remains running. Never commit credentials.

For interactive API documentation, explicitly enable Swagger for local use:

```bash
CF_DOCKER_DOCS_ENABLED=true docker compose --env-file .env.docker \
  -p campusflow-backend up -d --wait backend
```

Open <http://127.0.0.1:8080/swagger-ui.html>. Login at `/api/v1/auth/login`,
then use the returned access token with the bearer authorization scheme.
The static contract is `docs/openapi.json` (38 operations at the current
baseline); update it if the API changes.

## Synthetic demonstration data (optional)

```bash
bash scripts/campusflow-demo.sh --seed
```

Only run against a local demonstration database. This explicitly creates a new
batch of clearly labeled synthetic records via the public application API:
three facilities, one student account, three virtual devices, schedules,
favorites, historical readings, fresh readings and environmental measurements.
It also simulates one successful SET_OCCUPANCY command and checks a prediction
and crowd alert. It does not use direct SQL or bypass authentication. No real
campus facilities or hardware are created. Each invocation creates a distinct
batch; this is intentional, not idempotent. A partial failure may leave some
records; no automatic deletion is performed. Keep the printed state file path:
that private JSON contains the student credentials and virtual device keys.

To refresh the live demo readings later, run the command printed by the seeder:

```bash
bash scripts/campusflow-demo.sh --refresh /path/to/private/demo-state.json
```

Occupancy becomes stale after about 120 seconds without a new reading; the
simulated device becomes offline after about 60 seconds without communication.
Refresh just before demonstrating the UI. Do not mix virtual counters with
actual embedded devices; provision a new device/facility for hardware testing.
Never send the state JSON to GitLab or put device keys into frontend code.

## Integration contracts

- Web and mobile: JWT bearer access token, role-based permissions, `/api/v1`.
- Gateway: `X-API-Key`, registered numeric device ID for device routes and stable
  device identifier for occupancy events. Absolute counts, persistent sequence
  numbers, unique event UUIDs, UTC timestamps. Poll pending commands and report
  execution results; submit a new occupancy event after a successful correction.
- API references: `docs/auth-api.md`, `docs/telemetry-api.md`,
  `docs/commands-measurements-api.md`, `docs/discovery-api.md`,
  `docs/analytics-api.md`, `docs/openapi.json`.
- The backend binds to loopback by default. A phone or a gateway on another
  machine cannot use the host's `localhost`. Arrange a trusted test network or
  authenticated HTTPS tunnel, then configure client base URLs and exact browser
  CORS origins. Do not expose demo credentials or plain HTTP to the Internet.

## Acceptance demonstration (actual hardware still required)

1. Start the stack and confirm health; log in as administrator and student.
2. Create and browse facilities, schedules and favorites; student writes to
   administrator-only routes must be rejected.
3. Pair actual embedded devices and gateway; verify the firmware payload and
   sequence behavior against `docs/telemetry-api.md`.
4. Walk through the monitored entrance in both directions. Verify count and
   availability in both clients, then test lost connection and reconnection.
5. Send an administrator command; verify its physical effect and acknowledgment.
   Check environmental readings, statistics, predictions and notifications.
6. Restart containers without removing volumes; verify that data persists.
7. On a clean checkout, repeat setup and test the actual GitLab pipeline.

The demo script simulates the gateway; it does not validate BLE or firmware.
GitLab CI is configured but must be run in the authorized team repository.
Production HTTPS, operational backup/restore, rate limiting, refresh tokens and
hardware integration are separate tasks. Historical predictions are descriptive
averages, not an independently validated machine-learning model.

## Stop the stack

```bash
docker compose --env-file .env.docker -p campusflow-backend down
```

Do not use `down -v` unless you intend to delete the database volumes.
See `docs/docker.md` and `docs/ci.md` for more details.
MD
  if [[ -e docs/handover.md ]]; then
    cmp -s "$tmp" docs/handover.md || { echo 'Existing docs/handover.md differs; preserved. Review manually.' >&2; exit 1; }
    echo 'Kept docs/handover.md'
  else
    cp "$tmp" docs/handover.md
    echo 'Created docs/handover.md'
  fi
  echo 'No database changes. Use --seed explicitly to create synthetic demo data.'
  exit 0
fi
python3 - "$@" <<'PY'
import datetime as dt
import fcntl
import getpass
import json
import os
from pathlib import Path
import secrets
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from zoneinfo import ZoneInfo

UTC = dt.timezone.utc
PARIS = ZoneInfo('Europe/Paris')
base = os.environ.get('CAMPUSFLOW_DEMO_URL', 'http://127.0.0.1:8080').rstrip('/')
parts = urllib.parse.urlsplit(base)
if parts.scheme not in ('http', 'https') or parts.hostname not in ('localhost','127.0.0.1','::1') or parts.username or parts.password or parts.path or parts.query or parts.fragment:
    sys.exit('Only loopback API URLs are accepted by this demonstration script.')
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def req(method, path, *, body=None, token=None, key=None, expected=200):
    headers = {'Accept':'application/json'}
    if body is not None:
        headers['Content-Type']='application/json'
    if token:
        headers['Authorization']='Bearer '+token
    if key:
        headers['X-API-Key']=key
    request = urllib.request.Request(base+path, data=None if body is None else json.dumps(body).encode(), headers=headers, method=method)
    try:
        with opener.open(request,timeout=20) as r:
            status, data = r.status, r.read()
    except urllib.error.HTTPError as e:
        # Avoid dumping response bodies containing credentials.
        raise RuntimeError(f'{method} {path}: HTTP {e.code}, expected {expected}') from None
    if status != expected:
        raise RuntimeError(f'{method} {path}: HTTP {status}, expected {expected}')
    return json.loads(data) if data else None

def api(method,path,**kwargs):
    return req(method,'/api/v1'+path,**kwargs)

def instant(t):
    return t.astimezone(UTC).isoformat(timespec='microseconds').replace('+00:00','Z')

def now():
    return dt.datetime.now(UTC)

def check(condition, message):
    if not condition:
        raise RuntimeError(message)

def health():
    check(req('GET','/actuator/health').get('status')=='UP','Backend health not UP')

def login(email,password):
    return api('POST','/auth/login',body={'email':email,'password':password})

# Save the next sequence BEFORE sending each event, so an uncertain network
# outcome cannot cause sequence reuse. State updates use atomic rename.
def save():
    tmp = path.with_name(path.name+'.tmp-'+secrets.token_hex(4))
    fd = os.open(tmp,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
    try:
        with os.fdopen(fd,'w') as stream:
            json.dump(state,stream,indent=2)
            stream.write('\n'); stream.flush(); os.fsync(stream.fileno())
        os.replace(tmp,path)
    finally:
        if tmp.exists(): tmp.unlink()

def event(device, count, at):
    seq = device['nextSequence']
    device['nextSequence'] += 1
    save()
    result=api('POST','/occupancy/events',key=device['apiKey'],expected=201,body={
        'eventId':str(uuid.uuid4()),'deviceId':device['identifier'],
        'sequenceNumber':seq,'eventType':'SNAPSHOT','occupancy':count,'timestamp':instant(at)})
    check(result['outcome']=='APPLIED','New event not applied')
    check(result['current']['currentOccupancy']==count,'Unexpected current occupancy')

def refresh():
    for device in state['devices']:
        api('POST',f"/devices/{device['id']}/heartbeat",key=device['apiKey'],expected=204)
        event(device,device['currentOccupancy'],now())
        print(f"Refreshed facility {device['facilityId']}: {device['currentOccupancy']} people")

mode = sys.argv[1]
path = None
try:
    health()
    if mode=='--refresh':
        if len(sys.argv)!=3: sys.exit('Usage: --refresh STATE_FILE')
        path=Path(sys.argv[2]).expanduser().resolve(strict=True)
        check(path.is_file() and path.stat().st_uid==os.getuid() and path.stat().st_mode & 0o077==0,'State file must be owned by you and private (0600).')
        lockpath=path.with_suffix('.lock')
        lockfd=os.open(lockpath,os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600)
        with os.fdopen(lockfd,'w') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            state=json.loads(path.read_text())
            check(state['base']==base and state.get('complete') is True,'State must be from a completed seed on this API URL.')
            refresh()
        print('Live demo readings refreshed.')
    elif mode=='--seed':
        if len(sys.argv)!=2: sys.exit('Usage: --seed')
        try:
            terminal = open('/dev/tty', 'r')
        except OSError:
            sys.exit('Run --seed in an interactive terminal with a controlling TTY.')
        original_stdin = sys.stdin
        try:
            sys.stdin = terminal
            print('Creates new synthetic records in the running local database; does not delete existing data.')
            if input('Type DEMO to continue: ')!='DEMO': sys.exit('Cancelled.')
            email = input('Administrator email: ').strip()
            password = getpass.getpass('Administrator password: ')
        finally:
            sys.stdin = original_stdin
            terminal.close()
        admin=login(email,password)
        del password
        check(admin['user']['role']=='ADMIN','Administrator account required.')
        token=admin['accessToken']
        tag=secrets.token_hex(5)
        # This is deliberately outside the repository; no admin credentials are saved.
        directory=Path.home()/'.config/campusflow/demo'
        directory.mkdir(parents=True,mode=0o700,exist_ok=True)
        check(not directory.is_symlink() and directory.stat().st_uid==os.getuid() and directory.stat().st_mode & 0o077==0,'Demo directory must be private (chmod 700).')
        path=directory/f'{tag}.json'
        student={'email':f'demo-{tag}@example.com','password':secrets.token_urlsafe(24)}
        state={'base':base,'tag':tag,'complete':False,'student':student,'facilityIds':[],'devices':[]}
        save()
        print(f'Private demo state: {path}',flush=True)
        api('POST','/auth/register',expected=201,body={'firstName':'Demo','lastName':'Student',**student})
        user=login(**student); st=user['accessToken']
        check(user['user']['role']=='STUDENT','Demo account is not a student')
        api('PUT','/users/me/notification-preferences',token=st,body={'enabled':True,'crowdAlertsEnabled':True,'availabilityAlertsEnabled':True,'crowdThresholdPercent':80})
        target=(now().astimezone(PARIS)+dt.timedelta(days=1)).replace(hour=12,minute=0,second=0,microsecond=0)
        specs=[('Restaurant','RESTAURANT',150,132),('Library','LIBRARY',100,64),('Study room','STUDY_ROOM',30,8)]
        for name,kind,capacity,count in specs:
            facility=api('POST','/facilities',token=token,expected=201,body={'name':f'DEMO {tag} {name}','description':'Synthetic demonstration data; not a real monitored location.','type':kind,'address':'Demo campus, Saint-Etienne','capacity':capacity})
            fid=facility['id']; state['facilityIds'].append(fid); save()
            hours=[{'dayOfWeek':day,'openingTime':'08:00','closingTime':'20:00'} for day in ('MONDAY','TUESDAY','WEDNESDAY','THURSDAY','FRIDAY','SATURDAY','SUNDAY')]
            api('PUT',f'/facilities/{fid}/opening-hours',token=token,body={'hours':hours})
            identifier=f'DEMO-{tag}-{kind}'
            registered=api('POST','/devices',token=token,expected=201,body={'deviceIdentifier':identifier,'name':f'Virtual {name} counter','facilityId':fid})
            device={'id':registered['device']['id'],'identifier':identifier,'apiKey':registered['apiKey'],'facilityId':fid,'nextSequence':0,'currentOccupancy':count}
            state['devices'].append(device); save()
            # Four prior local weekday/hour slots; chronological sequence numbers.
            slot=target
            for weeks,fraction in ((4,.45),(3,.55),(2,.65),(1,.60)):
                event(device,round(capacity*fraction),slot-dt.timedelta(weeks=weeks)+dt.timedelta(minutes=15))
            event(device,round(capacity*.45),now())
            api('PUT',f'/favorites/{fid}',token=st)
            event(device,count,now())
            for kind_,value,unit in [('TEMPERATURE',22.5,'C'),('HUMIDITY',55,'%'),('LIGHT_RAW',450,'raw')]:
                api('POST',f"/devices/{device['id']}/measurements",key=device['apiKey'],expected=201,body={'measurementType':kind_,'value':value,'unit':unit,'timestamp':instant(now())})
            current=api('GET',f'/facilities/{fid}/occupancy',token=st)
            check(current['currentOccupancy']==count and current['status']=='LIVE','Unexpected live reading')
            print(f'Created demo facility {fid}: {name} ({count}/{capacity})',flush=True)
        device=state['devices'][1]; fid=device['facilityId']; did=device['id']
        cmd=api('POST',f'/devices/{did}/commands',token=token,expected=201,body={'commandType':'SET_OCCUPANCY','payload':{'occupancy':42}})
        pending=api('GET',f'/devices/{did}/commands/pending',key=device['apiKey'])
        check(any(x['id']==cmd['id'] for x in pending),'Simulated command missing from pending queue')
        ack=api('PATCH',f"/devices/{did}/commands/{cmd['id']}",key=device['apiKey'],body={'status':'SUCCESS'})
        check(ack['status']=='SUCCESS','Command acknowledgment failed')
        device['currentOccupancy']=42; save(); event(device,42,now())
        for device in state['devices']:
            fid=device['facilityId']
            prediction=api('GET',f'/facilities/{fid}/predictions?'+urllib.parse.urlencode({'target':instant(target)}),token=st)
            check(prediction['status']=='AVAILABLE','Prediction missing historical data')
            stats=api('GET',f'/facilities/{fid}/statistics',token=st)
            check(stats['summary']['sampleCount']>0,'Statistics have no samples')
        inbox=api('GET','/notifications',token=st)
        check(inbox['totalElements']>0,'No demo notification generated')
        refresh()
        state['complete']=True; save()
        print('Demo seed and HTTP smoke checks passed.')
        print('Student email:',student['email'])
        print('Student password and virtual device keys are in the private state file (not printed).')
        print('Refresh later: bash scripts/campusflow-demo.sh --refresh '+str(path))
    else:
        sys.exit('Unknown mode')
except (RuntimeError, ValueError, OSError, KeyError) as e:
    print(f'Demo failed: {e}',file=sys.stderr)
    if path:
        print(f'Private state path: {path}. Existing records may remain; no rollback or deletion was attempted.',file=sys.stderr)
    sys.exit(1)
PY
