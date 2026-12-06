// SPDX-License-Identifier: BSD-3-Clause
#ifndef MARBLEVIDEOBACKEND_H
#define MARBLEVIDEOBACKEND_H

#include <private/qdeclarativevideooutput_backend_p.h>

class MarbleVideoBackendPlugin final : public QObject, public QDeclarativeVideoBackendFactoryInterface
{
    Q_OBJECT
    Q_INTERFACES(QDeclarativeVideoBackendFactoryInterface)
    Q_PLUGIN_METADATA(IID QDeclarativeVideoBackendFactoryInterface_iid FILE "marblevideobackend.json")

public:
    QDeclarativeVideoBackend *create(QDeclarativeVideoOutput *parent) override;
};

#endif
