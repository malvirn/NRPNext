#!/usr/bin/env bash
set -euo pipefail

: "${SUPABASE_URL:?Set SUPABASE_URL to your BizFlo Supabase project URL}"
: "${SUPABASE_PUBLISHABLE_KEY:?Set SUPABASE_PUBLISHABLE_KEY to your Supabase publishable key}"

cat > web/auth/config.js <<EOF
window.BIZFLO_CONFIG = {
  supabaseUrl: "${SUPABASE_URL}",
  publishableKey: "${SUPABASE_PUBLISHABLE_KEY}"
};
EOF

npx wrangler pages deploy web/auth --project-name bizflo-auth --branch main
