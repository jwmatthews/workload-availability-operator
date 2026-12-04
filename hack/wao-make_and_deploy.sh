#!/usr/bin/env bash
# Stop on the first failed command, on unset variables, and on failures inside pipelines.
set -euo pipefail

# Run from the repo root no matter where the script was invoked from.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

export REG="${REG:-ttl.sh/$(uuidgen | tr '[:upper:]' '[:lower:]')}"
export VERSION="${VERSION:-5.1.0-$(date -u +%Y%m%d%H%M%S)}"
export IMG="${IMG:-$REG/workload-availability-operator:v$VERSION}"
export BUNDLE_IMG="${BUNDLE_IMG:-$REG/workload-availability-operator-bundle:v$VERSION}"
export CATALOG_IMG="${CATALOG_IMG:-$REG/workload-availability-operator-catalog:v$VERSION}"

# Confirm KUBECONFIG reaches the cluster before spending time on builds.
if ! oc whoami; then
  echo "ERROR: 'oc whoami' failed with KUBECONFIG=$KUBECONFIG" >&2
  exit 1
fi
echo "Using cluster: $(oc whoami --show-server)"

NS=openshift-workload-availability

# OLM installs nothing in a namespace with more than one OperatorGroup, and the Subscription shows
# no error when that happens. Check before the long build: reuse a single existing OperatorGroup
# (for example from the documented CLI install or the separate RHWA 5.8 operators), and create the
# one in config/catalog/subscription.yaml only when the namespace has none.
# A missing namespace returns an empty list; any other error (login, RBAC, API) stops the script.
existing_ogs=$(oc get operatorgroup -n "$NS" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
og_count=$(printf '%s' "$existing_ogs" | grep -c . || true)
if [ "$og_count" -gt 1 ]; then
  echo "ERROR: namespace $NS has $og_count OperatorGroups; OLM installs nothing until only one remains:" >&2
  printf '  %s\n' $existing_ogs >&2
  exit 1
fi
if [ "$og_count" -eq 1 ]; then
  # WAO supports only the AllNamespaces install mode: no targetNamespaces and no selector.
  og_scope=$(oc get operatorgroup "$existing_ogs" -n "$NS" -o jsonpath='{.spec.targetNamespaces}{.spec.selector}')
  if [ -n "$og_scope" ]; then
    echo "ERROR: OperatorGroup $NS/$existing_ogs targets specific namespaces ($og_scope);" \
      "WAO supports only AllNamespaces. Remove spec.targetNamespaces and spec.selector, or delete it." >&2
    exit 1
  fi
  echo "Reusing existing OperatorGroup $NS/$existing_ogs"
fi

make docker-build
make docker-push

make bundle-build
make bundle-push

grep -n 'workload-availability-operator:' bundle/manifests/*.clusterserviceversion.yaml

make catalog-build
make catalog-push

grep -n '^schema:\|^image:\|^name:' catalog/index.yaml

make catalog-source                # writes dist/catalogsource.yaml with your CATALOG_IMG
cat dist/catalogsource.yaml
oc apply -f dist/catalogsource.yaml

# When the tag is reused, the CatalogSource spec is "unchanged" and OLM keeps the old pod.
# Deleting it forces a fresh pull of the image just pushed.
oc -n openshift-marketplace delete pod -l olm.catalogSource=wao-poc-catalog --ignore-not-found

echo "Waiting for the catalog to serve..."
oc -n openshift-marketplace wait catalogsource/wao-poc-catalog \
  --for=jsonpath='{.status.connectionState.lastObservedState}'=READY --timeout=5m

echo "Waiting for the package to appear..."
until oc -n openshift-marketplace get packagemanifest workload-availability-operator >/dev/null 2>&1; do
  sleep 5
done

# Namespace, OperatorGroup and Subscription (installPlanApproval: Automatic). Leave the
# OperatorGroup out when the namespace already had one (checked before the build).
if [ "$og_count" -eq 1 ]; then
  bin/yq 'select(.kind != "OperatorGroup")' config/catalog/subscription.yaml | oc apply -f -
else
  oc apply -f config/catalog/subscription.yaml
fi

echo "Waiting for OLM to install the operator..."
oc -n "$NS" wait subscription/workload-availability-operator \
  --for=jsonpath='{.status.state}'=AtLatestKnown --timeout=10m
CSV=$(oc -n "$NS" get subscription workload-availability-operator -o jsonpath='{.status.installedCSV}')
oc -n "$NS" wait "csv/$CSV" --for=jsonpath='{.status.phase}'=Succeeded --timeout=10m

oc -n "$NS" get csv,deploy,pods
oc get workloadavailabilityconfig cluster

