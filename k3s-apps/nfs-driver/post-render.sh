#!/bin/sh
set -eu

# The phone hosts can resolve localhost to a non-loopback address.
exec yq '
  with(select((.kind == "DaemonSet" and .metadata.name == "csi-nfs-node") or
              (.kind == "Deployment" and .metadata.name == "csi-nfs-controller"));
    with(.spec.template.spec.containers[];
      with(select(.args != null); .args[] |= sub("^--http-endpoint=localhost:"; "--http-endpoint=127.0.0.1:")) |
      with(select(.livenessProbe.httpGet.host == "localhost"); .livenessProbe.httpGet.host = "127.0.0.1") |
      with(select(.readinessProbe.httpGet.host == "localhost"); .readinessProbe.httpGet.host = "127.0.0.1")
    )
  )
'
