/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_QTI_IMS_V7_H
#define MARBLE_QTI_IMS_V7_H

#include <gbinder.h>

#define QTI_IMS "vendor.qti.hardware.radio.ims.IImsRadio"
#define QTI_IMS_RESPONSE QTI_IMS "Response"
#define QTI_IMS_INDICATION QTI_IMS "Indication"
#define QTI_IMS_VERSION 7
#define QTI_IMS_HASH "8708383ed38b827eb6679991ee23cf0ea7eba3c5"

/* Stable AIDL transaction numbers from Slot B's V7 NDK library. */
enum {
    QTI_AIDL_HEADER_OFFSET = 8,
    QTI_AIDL_VENDOR_HEADER = 0x564e4452, /* VNDR */
    QTI_GET_HASH = 16777214,
    QTI_GET_VERSION = 16777215,
    QTI_SET_CALLBACK = 1,
    QTI_DIAL = 2,
    QTI_GET_REGISTRATION = 4,
    QTI_ANSWER = 5,
    QTI_HANGUP = 6,
    QTI_SET_REGISTRATION = 7,
    QTI_QUERY_SERVICE = 8,
    QTI_RESPONSE_DIAL = 1,
    QTI_RESPONSE_ANSWER = 2,
    QTI_RESPONSE_HANGUP = 3,
    QTI_RESPONSE_SET_REGISTRATION = 4,
    QTI_RESPONSE_QUERY_SERVICE = 5,
    QTI_RESPONSE_GET_REGISTRATION = 11,
    QTI_INDICATION_CALLS = 1,
    QTI_INDICATION_REGISTRATION = 4,
    QTI_INDICATION_SERVICE = 6,
    QTI_REGISTERED = 1,
    QTI_NOT_REGISTERED = 2,
    QTI_REGISTERING = 3,
    QTI_VOICE = 1,
    QTI_PS = 3,
    QTI_VOICE_ENABLED = 3,
    QTI_RTT_DISABLED = 1,
    QTI_PRESENTATION_DEFAULT = 3,
    QTI_CALL_ACTIVE = 1,
    QTI_CALL_WAITING = 6,
    QTI_CALL_ENDED = 7,
};

static inline GBinderLocalRequest *qti_vendor_request(GBinderClient *client,
    GBinderWriter *writer)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_init_writer(request, writer);
    /* The registry uses libgbinder's SYST header. Vendor libbinder requires
     * VNDR on transactions addressed directly to QCRIL's IMS objects. */
    gbinder_writer_overwrite_int32(writer, QTI_AIDL_HEADER_OFFSET, QTI_AIDL_VENDOR_HEADER);
    return request;
}

#endif
