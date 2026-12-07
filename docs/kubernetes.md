# Session 4: The generator on GKE

The event generator is built into a container image (`generator:v1`), pushed to Artifact
Registry (`europe-west3-docker.pkg.dev/cc-kaushik-515115/freight`), and runs as a
Deployment on my zonal GKE cluster `freight` (one e2-standard-4 node). Google runs the
control plane; I only see and pay for the node.

## kubectl get pods -o wide

```
NAME                         READY   STATUS    RESTARTS   AGE   IP           NODE                             NOMINATED NODE   READINESS GATES
generator-74574fb666-4stvj   1/1     Running   0          51s   10.44.0.20   gke-freight-main-8790ea95-fhr8   <none>           <none>
```

One generator pod, running on my single node `gke-freight-main-8790ea95-fhr8` with its
own cluster IP. The name is `<deployment>-<ReplicaSet hash>-<random pod ID>`.

## kubectl rollout history deployment/generator

```
deployment.apps/generator
REVISION  CHANGE-CAUSE
2         <none>
3         <none>
```

## What happened when I deleted the pod

When I deleted the generator pod `generator-74574fb666-ww57f`, a new pod
`generator-74574fb666-jqbc2` was running 8 seconds later, without me restarting anything.
The ReplicaSet part of the name (`74574fb666`) stayed the same because the configuration
didn't change; only the pod ID was new. The Deployment declares a desired state of one
replica; its controller saw zero running pods, compared that with the desired one, and
created a new pod to close the gap. This loop of comparing desired state with actual state
and fixing the difference is the core idea of Kubernetes, and it is the same mechanism that
brought my Kafka brokers back in session 5.

## Rollout and rollback

`kubectl set env deployment/generator MODE=air RATE=5` changed the pod template and created
revision 2 with a new ReplicaSet (`5dcdc888fc`). Kubernetes started the new pod before
stopping the old one (a rolling update), so the generator never stopped; afterwards it
produced only air events, five per second. `kubectl rollout undo` scaled the original
ReplicaSet (`74574fb666`) back up and the new one down: the logs showed mixed ocean and air
events at one per second again. Kubernetes recorded the restored configuration as revision 3,
which is why revision 1 is no longer listed. Because `rollout undo` changes the cluster but
not the file, the committed `k8s/generator.yaml` still describes the original configuration.