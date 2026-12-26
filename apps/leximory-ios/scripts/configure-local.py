#!/usr/bin/env python3
"""Copy only public Supabase configuration into the native build.

Defaults to https://leximory.com. Pass --api-url http://localhost:3001 for local development.
"""
import argparse
import json
import re
from pathlib import Path
from urllib.parse import urlparse

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument('--api-url', default='https://leximory.com')
args = parser.parse_args()

api = urlparse(args.api_url)
if not (api.scheme == 'https' or args.api_url == 'http://localhost:3001') or api.path not in ('', '/'):
    raise SystemExit('The API URL must be an https origin, or http://localhost:3001.')

root = Path(__file__).resolve().parents[3]
source = root / 'apps/leximory/.env'
values = {}
for line in source.read_text().splitlines():
    match = re.match(r'^(?:export\s+)?(NEXT_PUBLIC_SUPABASE_URL|NEXT_PUBLIC_SUPABASE_ANON_KEY)\s*=\s*(.*?)\s*$', line)
    if match:
        values[match[1]] = match[2].strip('"\'')
url = values.get('NEXT_PUBLIC_SUPABASE_URL')
key = values.get('NEXT_PUBLIC_SUPABASE_ANON_KEY')
if not url or not url.startswith('https://') or not key:
    raise SystemExit('Public Supabase URL and anon key are required in apps/leximory/.env.')

configuration = {'apiURL': args.api_url.rstrip('/'), 'supabaseURL': url, 'anonKey': key}
output = root / 'apps/leximory-ios/App/Resources/Connection.json'
output.write_text(json.dumps(configuration, indent=2) + '\n')
print(f'Native configuration created for {configuration["apiURL"]}. No private server keys are included.')
