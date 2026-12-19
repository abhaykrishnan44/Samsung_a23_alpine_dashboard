// Minimal QMI WLFW BDF/REGDB downloader for SM6225 (icnss + wlanmdsp)
#include <errno.h>
#include <fcntl.h>
#include <libqrtr.h>
#include <linux/qrtr.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#define WLFW_SERVICE_ID       69
#define QMI_WLFW_IND_REG_REQ  0x0020
#define QMI_WLFW_FW_READY_IND 0x0021
#define QMI_WLFW_CAP_REQ      0x0024
#define QMI_WLFW_BDF_DL_REQ   0x0025
#define QMI_WLFW_CAL_REP_REQ  0x0026
#define QMI_WLFW_MSA_READY_IND 0x002B

#define QMI_WLFW_MAX_DATA     6144
#define BDF_TYPE_BIN          0
#define BDF_TYPE_REGDB        4

#define WLFW_STATUS_FW_READY  0x02ULL
#define WLFW_STATUS_MSA_READY 0x04ULL

struct wlfw_ind_reg_req {
	uint8_t fw_ready_enable_valid;
	uint8_t fw_ready_enable;
	uint8_t init_cal_dl_enable_valid;
	uint8_t init_cal_dl_enable;
	uint8_t init_cal_up_enable_valid;
	uint8_t init_cal_up_enable;
	uint8_t msa_ready_enable_valid;
	uint8_t msa_ready_enable;
	uint8_t client_id_valid;
	uint32_t client_id;
};

struct wlfw_ind_reg_resp {
	struct qmi_response_type_v01 resp;
	uint8_t fw_status_valid;
	uint64_t fw_status;
};

struct wlfw_rf_chip_info {
	uint32_t chip_id;
	uint32_t chip_family;
};

struct wlfw_rf_board_info {
	uint32_t board_id;
};

struct wlfw_cap_req {
	char placeholder;
};

struct wlfw_cap_resp {
	struct qmi_response_type_v01 resp;
	uint8_t chip_info_valid;
	struct wlfw_rf_chip_info chip_info;
	uint8_t board_info_valid;
	struct wlfw_rf_board_info board_info;
};

struct wlfw_bdf_dl_req {
	uint8_t valid;
	uint8_t file_id_valid;
	int32_t file_id;
	uint8_t total_size_valid;
	uint32_t total_size;
	uint8_t seg_id_valid;
	uint32_t seg_id;
	uint8_t data_valid;
	uint32_t data_len;
	uint8_t data[QMI_WLFW_MAX_DATA];
	uint8_t end_valid;
	uint8_t end;
	uint8_t bdf_type_valid;
	uint8_t bdf_type;
};

struct wlfw_bdf_dl_resp {
	struct qmi_response_type_v01 resp;
	uint8_t host_bdf_data_valid;
	uint64_t host_bdf_data;
};

struct wlfw_cal_rep_req {
	uint32_t meta_data_len;
	int32_t meta_data[5];
	uint8_t xo_cal_data_valid;
	uint8_t xo_cal_data;
	uint8_t cal_remove_supported_valid;
	uint8_t cal_remove_supported;
};

struct wlfw_cal_rep_resp {
	struct qmi_response_type_v01 resp;
};

static struct qmi_elem_info wlfw_ind_reg_req_ei[] = {
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_ind_reg_req, fw_ready_enable_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_ind_reg_req, fw_ready_enable), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_ind_reg_req, init_cal_dl_enable_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_ind_reg_req, init_cal_dl_enable), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x12,
	  offsetof(struct wlfw_ind_reg_req, init_cal_up_enable_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x12,
	  offsetof(struct wlfw_ind_reg_req, init_cal_up_enable), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x13,
	  offsetof(struct wlfw_ind_reg_req, msa_ready_enable_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x13,
	  offsetof(struct wlfw_ind_reg_req, msa_ready_enable), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x15,
	  offsetof(struct wlfw_ind_reg_req, client_id_valid), NULL },
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0x15,
	  offsetof(struct wlfw_ind_reg_req, client_id), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_ind_reg_resp_ei[] = {
	{ QMI_STRUCT, 1, sizeof(struct qmi_response_type_v01), NO_ARRAY, 0x02,
	  offsetof(struct wlfw_ind_reg_resp, resp), qmi_response_type_v01_ei },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_ind_reg_resp, fw_status_valid), NULL },
	{ QMI_UNSIGNED_8_BYTE, 1, sizeof(uint64_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_ind_reg_resp, fw_status), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_rf_chip_info_ei[] = {
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0,
	  offsetof(struct wlfw_rf_chip_info, chip_id), NULL },
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0,
	  offsetof(struct wlfw_rf_chip_info, chip_family), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_rf_board_info_ei[] = {
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0,
	  offsetof(struct wlfw_rf_board_info, board_id), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_cap_req_ei[] = {
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_cap_resp_ei[] = {
	{ QMI_STRUCT, 1, sizeof(struct qmi_response_type_v01), NO_ARRAY, 0x02,
	  offsetof(struct wlfw_cap_resp, resp), qmi_response_type_v01_ei },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_cap_resp, chip_info_valid), NULL },
	{ QMI_STRUCT, 1, sizeof(struct wlfw_rf_chip_info), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_cap_resp, chip_info), wlfw_rf_chip_info_ei },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_cap_resp, board_info_valid), NULL },
	{ QMI_STRUCT, 1, sizeof(struct wlfw_rf_board_info), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_cap_resp, board_info), wlfw_rf_board_info_ei },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_bdf_dl_req_ei[] = {
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x01,
	  offsetof(struct wlfw_bdf_dl_req, valid), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_bdf_dl_req, file_id_valid), NULL },
	{ QMI_SIGNED_4_BYTE_ENUM, 1, sizeof(int32_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_bdf_dl_req, file_id), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_bdf_dl_req, total_size_valid), NULL },
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_bdf_dl_req, total_size), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x12,
	  offsetof(struct wlfw_bdf_dl_req, seg_id_valid), NULL },
	{ QMI_UNSIGNED_4_BYTE, 1, sizeof(uint32_t), NO_ARRAY, 0x12,
	  offsetof(struct wlfw_bdf_dl_req, seg_id), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x13,
	  offsetof(struct wlfw_bdf_dl_req, data_valid), NULL },
	{ QMI_DATA_LEN, 1, sizeof(uint16_t), NO_ARRAY, 0x13,
	  offsetof(struct wlfw_bdf_dl_req, data_len), NULL },
	{ QMI_UNSIGNED_1_BYTE, QMI_WLFW_MAX_DATA, sizeof(uint8_t), VAR_LEN_ARRAY, 0x13,
	  offsetof(struct wlfw_bdf_dl_req, data), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x14,
	  offsetof(struct wlfw_bdf_dl_req, end_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x14,
	  offsetof(struct wlfw_bdf_dl_req, end), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x15,
	  offsetof(struct wlfw_bdf_dl_req, bdf_type_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x15,
	  offsetof(struct wlfw_bdf_dl_req, bdf_type), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_bdf_dl_resp_ei[] = {
	{ QMI_STRUCT, 1, sizeof(struct qmi_response_type_v01), NO_ARRAY, 0x02,
	  offsetof(struct wlfw_bdf_dl_resp, resp), qmi_response_type_v01_ei },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_bdf_dl_resp, host_bdf_data_valid), NULL },
	{ QMI_UNSIGNED_8_BYTE, 1, sizeof(uint64_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_bdf_dl_resp, host_bdf_data), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_cal_rep_req_ei[] = {
	{ QMI_DATA_LEN, 1, sizeof(uint8_t), NO_ARRAY, 0x01,
	  offsetof(struct wlfw_cal_rep_req, meta_data_len), NULL },
	{ QMI_SIGNED_4_BYTE_ENUM, 5, sizeof(int32_t), VAR_LEN_ARRAY, 0x01,
	  offsetof(struct wlfw_cal_rep_req, meta_data), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_cal_rep_req, xo_cal_data_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x10,
	  offsetof(struct wlfw_cal_rep_req, xo_cal_data), NULL },
	{ QMI_OPT_FLAG, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_cal_rep_req, cal_remove_supported_valid), NULL },
	{ QMI_UNSIGNED_1_BYTE, 1, sizeof(uint8_t), NO_ARRAY, 0x11,
	  offsetof(struct wlfw_cal_rep_req, cal_remove_supported), NULL },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static struct qmi_elem_info wlfw_cal_rep_resp_ei[] = {
	{ QMI_STRUCT, 1, sizeof(struct qmi_response_type_v01), NO_ARRAY, 0x02,
	  offsetof(struct wlfw_cal_rep_resp, resp), qmi_response_type_v01_ei },
	{ QMI_EOTI, 0, 0, NO_ARRAY, QMI_COMMON_TLV_TYPE, 0, NULL }
};

static int g_txn = 1;
static int g_msa_ready = 0;

static int qmi_rpc(int sock, uint32_t node, uint32_t port, int msg_id,
		   const void *req, struct qmi_elem_info *req_ei,
		   void *resp, struct qmi_elem_info *resp_ei)
{
	static uint8_t tx_buf[8192];
	static uint8_t rx_buf[8192];
	struct qrtr_packet tx = { .data = tx_buf, .data_len = sizeof(tx_buf) };
	struct qrtr_packet pkt;
	struct sockaddr_qrtr sq;
	socklen_t sl;
	ssize_t len;
	int txn = g_txn++;
	unsigned int rtxn = 0, rmsg = 0;
	int rc;

	len = qmi_encode_message(&tx, QMI_REQUEST, msg_id, txn, req, req_ei);
	if (len < 0) {
		fprintf(stderr, "qmi_encode_message(0x%x) failed: %zd\n", msg_id, len);
		return -1;
	}
	if (qrtr_sendto(sock, node, port, tx.data, tx.data_len) < 0) {
		perror("qrtr_sendto");
		return -1;
	}

	for (;;) {
		struct pollfd pfd = { .fd = sock, .events = POLLIN };
		rc = poll(&pfd, 1, 5000);
		if (rc <= 0) {
			fprintf(stderr, "poll timeout waiting for msg 0x%x resp\n", msg_id);
			return -1;
		}
		sl = sizeof(sq);
		len = recvfrom(sock, rx_buf, sizeof(rx_buf), 0, (void *)&sq, &sl);
		if (len <= 0)
			return -1;
		if (qrtr_decode(&pkt, rx_buf, len, &sq) < 0)
			continue;
		if (pkt.type == QRTR_TYPE_DEL_SERVER && pkt.node == node && pkt.port == port)
			return -2;
		if (pkt.type != QRTR_TYPE_DATA)
			continue;
		if (qmi_decode_header(&pkt, &rmsg) < 0)
			continue;
		if (rmsg == QMI_WLFW_MSA_READY_IND) {
			printf("Received MSA_READY_IND during RPC\n");
			g_msa_ready = 1;
			continue;
		}
		if ((int)rmsg != msg_id) {
			printf("Ignoring QMI msg 0x%x while waiting for 0x%x\n", rmsg, msg_id);
			continue;
		}
		if (qmi_decode_message(resp, &rtxn, &pkt, QMI_RESPONSE, msg_id, resp_ei) < 0) {
			fprintf(stderr, "qmi_decode_message(0x%x) failed\n", msg_id);
			return -1;
		}
		if ((int)rtxn == txn)
			return 0;
	}
}

static int download_file(int sock, uint32_t node, uint32_t port,
			 const char *path, uint8_t bdf_type)
{
	struct stat st;
	int fd = open(path, O_RDONLY);
	if (fd < 0) {
		perror(path);
		return -1;
	}
	if (fstat(fd, &st) < 0 || st.st_size <= 0) {
		close(fd);
		return -1;
	}
	uint8_t *buf = malloc((size_t)st.st_size);
	if (!buf) {
		close(fd);
		return -1;
	}
	ssize_t n = read(fd, buf, (size_t)st.st_size);
	close(fd);
	if (n != st.st_size) {
		free(buf);
		return -1;
	}

	printf("Downloading %s (%zd bytes, bdf_type=%u)...\n", path, n, bdf_type);

	size_t remaining = (size_t)n;
	size_t off = 0;
	uint32_t seg = 0;
	while (remaining > 0) {
		static struct wlfw_bdf_dl_req req;
		struct wlfw_bdf_dl_resp resp;
		memset(&req, 0, sizeof(req));
		memset(&resp, 0, sizeof(resp));

		req.valid = 1;
		req.file_id_valid = 1;
		req.file_id = 0;
		req.total_size_valid = 1;
		req.total_size = (uint32_t)n;
		req.seg_id_valid = 1;
		req.seg_id = seg;
		req.data_valid = 1;
		req.end_valid = 1;
		req.bdf_type_valid = 1;
		req.bdf_type = bdf_type;

		if (remaining > QMI_WLFW_MAX_DATA) {
			req.data_len = QMI_WLFW_MAX_DATA;
			req.end = 0;
		} else {
			req.data_len = (uint32_t)remaining;
			req.end = 1;
		}
		memcpy(req.data, buf + off, req.data_len);

		int r = qmi_rpc(sock, node, port, QMI_WLFW_BDF_DL_REQ,
				&req, wlfw_bdf_dl_req_ei,
				&resp, wlfw_bdf_dl_resp_ei);
		if (r < 0) {
			free(buf);
			return r;
		}
		if (resp.resp.result != 0) {
			fprintf(stderr, "BDF download %s seg %u failed: result=%u error=%u\n",
				path, seg, resp.resp.result, resp.resp.error);
			free(buf);
			return -1;
		}
		remaining -= req.data_len;
		off += req.data_len;
		seg++;
	}
	printf("Downloaded %s OK (%u segments)\n", path, seg);
	free(buf);
	return 0;
}

static void do_bdf_sequence(int sock, uint32_t node, uint32_t port)
{
	/* Give icnss a moment to complete MSA + hw_power_on */
	usleep(200000);

	struct wlfw_cap_req cap_req = {0};
	struct wlfw_cap_resp cap_resp;
	memset(&cap_resp, 0, sizeof(cap_resp));

	if (qmi_rpc(sock, node, port, QMI_WLFW_CAP_REQ,
		    &cap_req, wlfw_cap_req_ei,
		    &cap_resp, wlfw_cap_resp_ei) == 0) {
		printf("WLFW CAP: res=%u err=%u chip_id=0x%x family=0x%x board_id=0x%x\n",
		       cap_resp.resp.result, cap_resp.resp.error,
		       cap_resp.chip_info_valid ? cap_resp.chip_info.chip_id : 0,
		       cap_resp.chip_info_valid ? cap_resp.chip_info.chip_family : 0,
		       cap_resp.board_info_valid ? cap_resp.board_info.board_id : 0xff);
	}

	uint32_t board_id = cap_resp.board_info_valid ? cap_resp.board_info.board_id : 0xff;
	char bdf_path[256] = "/vendor/firmware/wlan/qca_cld/bdwlan.bin";
	if (board_id != 0xff) {
		char cand[256];
		snprintf(cand, sizeof(cand), "/vendor/firmware_mnt/image/bdwlan.%x", board_id);
		if (access(cand, R_OK) == 0) {
			snprintf(bdf_path, sizeof(bdf_path), "%s", cand);
		} else {
			snprintf(cand, sizeof(cand), "/vendor/firmware_mnt/image/bdwlan.b%02x", board_id);
			if (access(cand, R_OK) == 0)
				snprintf(bdf_path, sizeof(bdf_path), "%s", cand);
		}
	}

	download_file(sock, node, port, "/vendor/firmware/wlan/qca_cld/regdb.bin", BDF_TYPE_REGDB);
	download_file(sock, node, port, bdf_path, BDF_TYPE_BIN);

	struct wlfw_cal_rep_req cal_req;
	struct wlfw_cal_rep_resp cal_resp;
	memset(&cal_req, 0, sizeof(cal_req));
	memset(&cal_resp, 0, sizeof(cal_resp));
	if (qmi_rpc(sock, node, port, QMI_WLFW_CAL_REP_REQ,
		    &cal_req, wlfw_cal_rep_req_ei,
		    &cal_resp, wlfw_cal_rep_resp_ei) == 0) {
		printf("WLFW CAL_REPORT: res=%u err=%u\n", cal_resp.resp.result, cal_resp.resp.error);
	}
}

int main(void)
{
	setlinebuf(stdout);
	setlinebuf(stderr);

	int sock = qrtr_open(0);
	if (sock < 0)
		return 1;
	if (qrtr_new_lookup(sock, WLFW_SERVICE_ID, 0, 0) < 0)
		return 1;

	uint32_t cur_node = 0, cur_port = 0;
	int active = 0;
	int provisioned = 0;
	uint8_t buf[4096];

	for (;;) {
		struct pollfd pfd = { .fd = sock, .events = POLLIN };
		if (poll(&pfd, 1, -1) <= 0)
			continue;
		struct sockaddr_qrtr sq;
		socklen_t sl = sizeof(sq);
		ssize_t len = recvfrom(sock, buf, sizeof(buf), 0, (void *)&sq, &sl);
		if (len <= 0)
			continue;
		struct qrtr_packet pkt;
		if (qrtr_decode(&pkt, buf, len, &sq) < 0)
			continue;
		if (pkt.type == QRTR_TYPE_NEW_SERVER && pkt.service == WLFW_SERVICE_ID) {
			if (!active || cur_node != pkt.node || cur_port != pkt.port) {
				cur_node = pkt.node;
				cur_port = pkt.port;
				active = 1;
				provisioned = 0;
				g_msa_ready = 0;
				printf("Found WLFW service at %u:%u\n", cur_node, cur_port);

				struct wlfw_ind_reg_req reg = {
					.fw_ready_enable_valid = 1, .fw_ready_enable = 1,
					.init_cal_dl_enable_valid = 1, .init_cal_dl_enable = 1,
					.init_cal_up_enable_valid = 1, .init_cal_up_enable = 1,
					.msa_ready_enable_valid = 1, .msa_ready_enable = 1,
					.client_id_valid = 1, .client_id = 0x444d4f4e,
				};
				struct wlfw_ind_reg_resp rresp;
				memset(&rresp, 0, sizeof(rresp));
				if (qmi_rpc(sock, cur_node, cur_port, QMI_WLFW_IND_REG_REQ,
					    &reg, wlfw_ind_reg_req_ei,
					    &rresp, wlfw_ind_reg_resp_ei) == 0) {
					printf("IND_REG: res=%u err=%u fw_status_valid=%u status=0x%llx\n",
					       rresp.resp.result, rresp.resp.error,
					       rresp.fw_status_valid,
					       (unsigned long long)rresp.fw_status);
					if (rresp.fw_status_valid && (rresp.fw_status & WLFW_STATUS_FW_READY)) {
						printf("FW already ready, skipping BDF\n");
						provisioned = 1;
					} else if (g_msa_ready ||
						   (rresp.fw_status_valid && (rresp.fw_status & WLFW_STATUS_MSA_READY))) {
						do_bdf_sequence(sock, cur_node, cur_port);
						provisioned = 1;
					}
				}
			}
		} else if (pkt.type == QRTR_TYPE_DEL_SERVER && active &&
			   pkt.node == cur_node && pkt.port == cur_port) {
			printf("WLFW service %u:%u removed\n", cur_node, cur_port);
			active = 0;
			provisioned = 0;
			g_msa_ready = 0;
		} else if (pkt.type == QRTR_TYPE_DATA && active && !provisioned) {
			unsigned int msg_id = 0;
			if (qmi_decode_header(&pkt, &msg_id) == 0) {
				printf("Event loop QMI msg 0x%x\n", msg_id);
				if (msg_id == QMI_WLFW_MSA_READY_IND) {
					g_msa_ready = 1;
					do_bdf_sequence(sock, cur_node, cur_port);
					provisioned = 1;
				}
			}
		} else if (pkt.type == QRTR_TYPE_DATA) {
			unsigned int msg_id = 0;
			if (qmi_decode_header(&pkt, &msg_id) == 0)
				printf("Post-provision QMI msg 0x%x\n", msg_id);
		}
	}
	return 0;
}
