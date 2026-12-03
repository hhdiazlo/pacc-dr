# Planning Analytics Certified Containers - Disaster Recovery custom approach


This repository contains a custom approach to setup and test a PACC flip from Cluster 1 to Cluster 2.

The documented procedure is based on PACC v 3.1.11

# High level procedure

## Cluster 1

Standard installation of PACC in Cluster 1 per the product documentation

[Preparing to install](https://www.ibm.com/docs/en/planning-analytics/3.1.0?topic=containers-preparing-install)

[Installing the Planning Analytics Operators](https://www.ibm.com/docs/en/planning-analytics/3.1.0?topic=containers-installing-planning-analytics-operators)

[Deploying Planning Analytics instance](https://www.ibm.com/docs/en/planning-analytics/3.1.0?topic=containers-deploying-planning-analytics-instance)

## Cluster 2

Procedure for cluster 2 comprises 2 parts
1. Prepare Cluster 2
2. Perform Flip to Cluster 2


Detailed procedure is available [here](./PACC_DR-DC-2_Setup.md)



# PACC deployment architecture

[Deployment architecure - Drawio version](architecture/pacc-standard-architecture.drawio)
![Deployment architecture](architecture/pacc-standard-architecture.png)



# Acknowledgments

Thanks to my colleagues who were directly involved in this efort:

* [Divyesh Shah](divyeshshah@us.ibm.com)
* [Charbel Abou-Khalil](charbel.abou-khalil@ca.ibm.com)
* [Jimmy Williams](james.williams@ibm.com)
* [Michael Schapira](michael.schapira@us.ibm.com)
* [Nicolas Joly](njoly@us.ibm.com)
* [Patrick Leddy](Patrick.Leddy@ibm.com)

Author:
[Hector Diaz](hhdiazlo@us.ibm.com)

