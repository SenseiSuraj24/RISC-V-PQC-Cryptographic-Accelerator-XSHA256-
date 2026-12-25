# Reference library index

Generated 2026-12-22. Every file below was downloaded from the publisher/author/standards site and its first page was checked against the expected title. PDFs are **not committed to git** (`.gitignore`), because third-party copyright and licences vary; the roadmap and this index are tracked.

## A. Downloaded PDFs (22 files)

| File | Pages | KB |
|---|---|---|
| `bg_Gidney-Ekera2019_arXiv1905-09749.pdf` | 31 | 1254 |
| `bg_Gidney2025_arXiv2505-15917.pdf` | 40 | 4077 |
| `bg_Grover_arXiv-quant-ph9605043.pdf` | 8 | 65 |
| `bg_Shor_arXiv-quant-ph9508027.pdf` | 28 | 308 |
| `riscv_CryptRISC_arXiv2602-20285.pdf` | 13 | 3257 |
| `riscv_CryptoRV_arXiv2602-04415.pdf` | 6 | 6129 |
| `riscv_HQC-codesign_arXiv2301-04888.pdf` | 7 | 396 |
| `riscv_SAILOR_arXiv2602-24166.pdf` | 13 | 753 |
| `riscv_SHA3-instruction_arXiv2508-20653.pdf` | 7 | 1539 |
| `security_SLasH-DSA_arXiv2509-13048.pdf` | 17 | 423 |
| `slhdsa_Intel-SPHINCSplus-opt_NISTPQC2022.pdf` | 6 | 471 |
| `slhdsa_Kolbl_param-note_NISTPQC2024.pdf` | 11 | 411 |
| `slhdsa_Saarinen_NISTPQC2024_accelerating.pdf` | 20 | 1194 |
| `std_FIPS180-4_SHA.pdf` | 36 | 813 |
| `std_FIPS203_ML-KEM.pdf` | 56 | 1222 |
| `std_FIPS204_ML-DSA.pdf` | 65 | 3214 |
| `std_FIPS205_SLH-DSA.pdf` | 61 | 1031 |
| `std_NIST_IR8547_transition-draft.pdf` | 30 | 866 |
| `std_SP800-208_stateful-HBS.pdf` | 59 | 852 |
| `survey_NIST-PQC-STM32-FPGA_arXiv2606-15744.pdf` | 5 | 877 |
| `survey_PQC-IoT_arXiv2401-17538.pdf` | 13 | 1196 |
| `survey_PQC-comprehensive_arXiv2510-10436.pdf` | 32 | 2242 |

Notes
* `std_NIST_IR8547_transition-draft.pdf` is NIST's initial public draft; NIST has marked that file as a **withdrawn draft**. Check <https://csrc.nist.gov/pubs/ir/8547/ipd> for the current status before citing.
* `slhdsa_Saarinen_NISTPQC2024_accelerating.pdf` is the NIST-conference version of the SLotH paper ("Accelerating SLH-DSA by Two Orders of Magnitude with a Single Hash Unit"); the ePrint version (2024/367) was not fetchable.
* `riscv_SAILOR_...` is an arXiv preprint marked "under review" at IEEE Transactions on Computers; the others from arXiv are preprints unless a published version is stated.

## B. Not downloaded: fetch these manually (library/IEEE Xplore/browser)

Reasons: `eprint.iacr.org` and `tches.iacr.org` serve a bot-challenge page to automated clients (I did not try to bypass it); other hosts are outside this session's network allow-list; IEEE/ACM/Springer items are paywalled. Open them in a normal browser; most ePrint and TCHES papers are free there.

| Paper | Where to get it | Priority |
|---|---|---|
| Karl, Schupp, Sigl - *Impact of Hash Primitives and Communication Overhead for Hardware-Accelerated SPHINCS+* | <https://eprint.iacr.org/2023/1767> | **Core** |
| Deshpande et al. - *SPHINCSLET* (ACM TECS 2025) | <https://caslab.io/publications/deshpande2025sphincslet.pdf>; ePrint number to be verified (search suggested 2025/621) | **Core** |
| Bernstein et al. - *The SPHINCS+ Signature Framework* (CCS 2019) and the SPHINCS+ specification | <https://eprint.iacr.org/2019/1086>; <https://sphincs.org> | **Core** |
| Amiet, Curiger, Zbinden - *FPGA-based Accelerator for SPHINCS-256* (TCHES 2018) | <https://tches.iacr.org/index.php/TCHES/article/view/831> | High |
| Amiet et al. - *FPGA-based SPHINCS+ Implementations: Mind the Glitch* (IEEE DSD 2020) | <https://conferences.computer.org/dsd/pdfs/DSD2020-3gccs2DX4TPUFhzwStqjoz/953500a229/953500a229.pdf> | High |
| Fraunhofer AISEC - *To Be, or Not to Be Stateful: Post-Quantum Secure Boot using Hash-Based Signatures* | <https://eprint.iacr.org/2022/1198> | High |
| Wang et al. - XMSS software/hardware co-design on RISC-V (SAC 2019) | <https://eprint.iacr.org/2018/1225>; <https://par.nsf.gov/servlets/purl/10112210> | High |
| Genet - *On Protecting SPHINCS+ Against Fault Attacks* (TCHES 2023) | <https://doaj.org/article/4d208025f79744cb992e94a569ce45ff> (find the TCHES/ePrint link there) | High |
| Cheng, Grosschaedl, Marshall, Page, Pham - *RISC-V ISEs for Lightweight Symmetric Cryptography* (TCHES 2023) | <https://orbilu.uni.lu/bitstream/10993/54822/1/TCHES2023.pdf> | High |
| Marshall et al. - *The design of scalar AES instruction set extensions for RISC-V* (TCHES 2021) | search title on ePrint (ID not verified) | Medium |
| Kannwischer et al. - *pqm4* | search title on ePrint (ID not verified) | Medium |
| Generalised hypertree SPHINCS+ parameters (2025) | <https://eprint.iacr.org/2025/2236> (title not verified) | Medium |
| *Ascon-Sign2* RISC-V co-design | search ePrint for the title (ID not verified) | Low |
| Lee, Kim, Kim - RISC-V ISA extension for NIST PQC standards | <https://pmc.ncbi.nlm.nih.gov/articles/PMC10708755> | Medium |
| Mosca - *Cybersecurity in an era with quantum computers: will we be ready?* | search title on ePrint (2015) | Low |
| SPHINCS+ on Cortex-M4 optimised for FIDO keys (2025) | <https://eprint.iacr.org/2025/298> (title not verified) | Low |
| RISC-V Scalar Cryptography Extensions v1.0.1 | <https://docs.riscv.org/reference/isa/unpriv/scalar-crypto.html>; release PDFs at <https://github.com/riscv/riscv-crypto> | **Core** |
| RISC-V Unprivileged ISA manual | <https://github.com/riscv/riscv-isa-manual> | Medium |
| PicoRV32 and its PCPI documentation | <https://github.com/YosysHQ/picorv32> | **Core** |
| Amdahl (1967), AFIPS | no free official PDF; cite from the library | Low |

Anything marked "not verified" is a pointer from memory or a search snippet, not a confirmed match; check title and authors before citing.
