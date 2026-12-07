# Holiday Rush Cockpit on InterSystems Supply Chain Orchestrator (SCO) Community Edition
ARG IMAGE=containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
FROM $IMAGE

COPY --chown=${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} . /home/irisowner/hrc

# Start IRIS, install IPM and the app into the SC namespace (data, cubes, KPIs, REST API,
# dashboard, humidity pipeline), then stop IRIS so the image ships with everything in place.
RUN iris start IRIS \
 && iris session IRIS < /home/irisowner/hrc/iris.script \
 && iris stop IRIS quietly
