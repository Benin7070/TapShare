use flutter_rust_bridge::frb;
use crate::frb_generated::StreamSink;
use anyhow::{anyhow, Result};
use quinn::{Endpoint, ServerConfig, ClientConfig, TransportConfig, VarInt};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::ring::default_provider;
use std::sync::Arc;
use std::net::SocketAddr;
use std::path::PathBuf;
use tokio::fs::{File, OpenOptions};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::mpsc;
use std::sync::atomic::{AtomicBool, Ordering};

static CANCEL_FLAG: AtomicBool = AtomicBool::new(false);

#[derive(Clone)]
pub struct TransferProgressMsg {
    pub file_id: String,
    pub file_name: String,
    pub total_bytes: u64,
    pub bytes_transferred: u64,
    pub status: String,
    pub error: Option<String>,
}

/// Dynamically calculates an optimal chunk size based on the total file size.
/// Larger files get larger chunks to minimize syscall overhead.
fn calculate_chunk_size(total_bytes: u64) -> usize {
    const KB: u64 = 1024;
    const MB: u64 = 1024 * KB;
    const GB: u64 = 1024 * MB;

    if total_bytes < 10 * MB {
        64 * KB as usize // 64 KB for small files
    } else if total_bytes < 100 * MB {
        256 * KB as usize // 256 KB for medium files
    } else if total_bytes < 1 * GB {
        1 * MB as usize // 1 MB for large files
    } else {
        4 * MB as usize // 4 MB for huge files (> 1GB)
    }
}

/// Dynamically calculates the optimal MPSC channel capacity (buffer size) 
/// based on the total file size to prevent the network from starving, 
/// while strictly capping max RAM usage to avoid OOM crashes.
fn calculate_channel_capacity(total_bytes: u64, chunk_size: usize) -> usize {
    const KB: u64 = 1024;
    const MB: u64 = 1024 * KB;
    const GB: u64 = 1024 * MB;

    let target_buffer_bytes = if total_bytes < 100 * MB {
        32 * MB // 32MB buffer for small/medium files
    } else if total_bytes < 1 * GB {
        128 * MB // 128MB buffer for large files
    } else {
        256 * MB // 256MB buffer for huge files (very safe for modern devices)
    };

    std::cmp::max(2, (target_buffer_bytes as usize) / chunk_size)
}

#[derive(Debug)]
struct SkipServerVerification;

impl SkipServerVerification {
    fn new() -> Arc<Self> {
        Arc::new(Self)
    }
}

impl ServerCertVerifier for SkipServerVerification {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: rustls::pki_types::UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &rustls::DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn verify_tls13_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &rustls::DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn supported_verify_schemes(&self) -> Vec<rustls::SignatureScheme> {
        default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

fn generate_dummy_cert() -> Result<(Vec<CertificateDer<'static>>, PrivateKeyDer<'static>)> {
    let cert = rcgen::generate_simple_self_signed(vec!["localhost".into()])
        .map_err(|e| anyhow::anyhow!("cert gen error: {}", e))?;
    let cert_der = cert.serialize_der().map_err(|e| anyhow::anyhow!("cert der error: {}", e))?;
    let key_der = cert.serialize_private_key_der();
    
    let key = PrivateKeyDer::Pkcs8(key_der.into());
    let certs = vec![CertificateDer::from(cert_der)];
    Ok((certs, key))
}

fn configure_server() -> Result<ServerConfig> {
    let (certs, key) = generate_dummy_cert()?;
    let mut server_crypto = rustls::ServerConfig::builder_with_provider(Arc::new(default_provider()))
        .with_safe_default_protocol_versions()?
        .with_no_client_auth()
        .with_single_cert(certs, key)?;
    
    server_crypto.alpn_protocols = vec![b"tapshare-quic".to_vec()];
    
    let quic_server_crypto = quinn::crypto::rustls::QuicServerConfig::try_from(server_crypto)
        .map_err(|e| anyhow::anyhow!("quic server config error: {:?}", e))?;
    let mut server_config = ServerConfig::with_crypto(Arc::new(quic_server_crypto));
    Arc::get_mut(&mut server_config.transport)
        .unwrap()
        .max_concurrent_uni_streams(VarInt::from_u32(100));
        
    Ok(server_config)
}

fn configure_client() -> Result<ClientConfig> {
    let mut crypto = rustls::ClientConfig::builder_with_provider(Arc::new(default_provider()))
        .with_safe_default_protocol_versions()?
        .dangerous()
        .with_custom_certificate_verifier(SkipServerVerification::new())
        .with_no_client_auth();
        
    crypto.alpn_protocols = vec![b"tapshare-quic".to_vec()];

    let quic_client_crypto = quinn::crypto::rustls::QuicClientConfig::try_from(crypto)
        .map_err(|e| anyhow::anyhow!("quic client config error: {:?}", e))?;
    let mut client_config = ClientConfig::new(Arc::new(quic_client_crypto));
    let mut transport = TransportConfig::default();
    transport.max_idle_timeout(Some(std::time::Duration::from_secs(60).try_into()?));
    client_config.transport_config(Arc::new(transport));

    Ok(client_config)
}

#[frb(sync)]
pub fn stop_quic_server() {
    CANCEL_FLAG.store(true, Ordering::SeqCst);
}

#[frb]
pub async fn start_quic_server(
    port: u16,
    save_directory: String,
    _session_key: Option<Vec<u8>>,
    sink: StreamSink<TransferProgressMsg>,
) -> Result<u16> {
    CANCEL_FLAG.store(false, Ordering::SeqCst);
    
    let server_config = configure_server()?;
    let bind_addr: SocketAddr = format!("0.0.0.0:{}", port).parse()?;
    
    let endpoint = Endpoint::server(server_config, bind_addr)?;
    let bound_port = endpoint.local_addr()?.port();
    
    tokio::spawn(async move {
        while let Some(incoming) = endpoint.accept().await {
            let sink_clone = sink.clone();
            let save_dir_clone = save_directory.clone();
            
            tokio::spawn(async move {
                if let Ok(connection) = incoming.await {
                    if let Ok((mut send, mut recv)) = connection.accept_bi().await {
                        
                        let _ = sink_clone.add(TransferProgressMsg {
                            file_id: "".to_string(),
                            file_name: "Incoming File".to_string(),
                            total_bytes: 0,
                            bytes_transferred: 0,
                            status: "connecting".to_string(),
                            error: None,
                        });
                        
                        // 1. Handshake
                        let mut meta_len_buf = [0u8; 8];
                        if recv.read_exact(&mut meta_len_buf).await.is_err() { return; }
                        let meta_len = u64::from_le_bytes(meta_len_buf) as usize;
                        
                        let mut meta_buf = vec![0u8; meta_len];
                        if recv.read_exact(&mut meta_buf).await.is_err() { return; }
                        
                        let metadata_str = String::from_utf8_lossy(&meta_buf);
                        let parts: Vec<&str> = metadata_str.split('|').collect();
                        if parts.len() != 2 { return; }
                        
                        let file_name = parts[0].to_string();
                        let total_bytes: u64 = parts[1].parse().unwrap_or(0);
                        
                        let file_path = PathBuf::from(&save_dir_clone).join(&file_name);
                        let tmp_file_path = PathBuf::from(&save_dir_clone).join(format!("{}.tmp", file_name));
                        
                        let mut file = match OpenOptions::new().create(true).write(true).truncate(true).open(&tmp_file_path).await {
                            Ok(f) => f,
                            Err(e) => {
                                let _ = sink_clone.add(TransferProgressMsg {
                                    file_id: "".to_string(),
                                    file_name,
                                    total_bytes,
                                    bytes_transferred: 0,
                                    status: "failed".to_string(),
                                    error: Some(e.to_string()),
                                });
                                return;
                            }
                        };
                        
                        // 2. Decouple Network and Disk I/O using channels
                        let chunk_size = calculate_chunk_size(total_bytes);
                        
                        // Dynamically scale the buffer based on file size to prevent network stalling
                        let channel_capacity = calculate_channel_capacity(total_bytes, chunk_size);
                        let (tx, mut rx) = mpsc::channel::<Vec<u8>>(channel_capacity);
                        
                        let _ = sink_clone.add(TransferProgressMsg {
                            file_id: "".to_string(),
                            file_name: file_name.clone(),
                            total_bytes,
                            bytes_transferred: 0,
                            status: "transferring".to_string(),
                            error: None,
                        });

                        // Network Consumer Task
                        let network_task = tokio::spawn(async move {
                            let mut chunk = vec![0u8; chunk_size];
                            loop {
                                if CANCEL_FLAG.load(Ordering::SeqCst) { break; }
                                match recv.read(&mut chunk).await {
                                    Ok(Some(n)) => {
                                        if n == 0 { break; }
                                        let data = chunk[..n].to_vec();
                                        if tx.send(data).await.is_err() {
                                            break; // Receiver (Disk Task) dropped
                                        }
                                    }
                                    Ok(None) => break,
                                    Err(_) => break,
                                }
                            }
                        });

                        // Disk Writer Task
                        let sink_for_disk = sink_clone.clone();
                        let fname_for_disk = file_name.clone();
                        let final_path_for_disk = file_path.clone();
                        let tmp_path_for_disk = tmp_file_path.clone();
                        
                        let disk_task = tokio::spawn(async move {
                            let mut bytes_transferred = 0;
                            let mut was_cancelled = false;
                            
                            while let Some(data) = rx.recv().await {
                                if CANCEL_FLAG.load(Ordering::SeqCst) {
                                    was_cancelled = true;
                                    break;
                                }
                                if let Err(e) = file.write_all(&data).await {
                                    let _ = sink_for_disk.add(TransferProgressMsg {
                                        file_id: "".to_string(),
                                        file_name: fname_for_disk.clone(),
                                        total_bytes,
                                        bytes_transferred,
                                        status: "failed".to_string(),
                                        error: Some(e.to_string()),
                                    });
                                    let _ = tokio::fs::remove_file(&tmp_path_for_disk).await;
                                    return false; // Failed
                                }
                                bytes_transferred += data.len() as u64;
                                
                                let _ = sink_for_disk.add(TransferProgressMsg {
                                    file_id: "".to_string(),
                                    file_name: fname_for_disk.clone(),
                                    total_bytes,
                                    bytes_transferred,
                                    status: "transferring".to_string(),
                                    error: None,
                                });
                            }
                            
                            if was_cancelled || bytes_transferred < total_bytes {
                                let _ = sink_for_disk.add(TransferProgressMsg {
                                    file_id: "".to_string(),
                                    file_name: fname_for_disk.clone(),
                                    total_bytes,
                                    bytes_transferred,
                                    status: "failed".to_string(),
                                    error: Some("Transfer interrupted".to_string()),
                                });
                                let _ = tokio::fs::remove_file(&tmp_path_for_disk).await;
                                return false; // Failed
                            }
                            
                            // Success: rename .tmp to final file
                            let _ = tokio::fs::rename(&tmp_path_for_disk, &final_path_for_disk).await;
                            
                            let _ = sink_for_disk.add(TransferProgressMsg {
                                file_id: "".to_string(),
                                file_name: fname_for_disk.clone(),
                                total_bytes,
                                bytes_transferred,
                                status: "completed".to_string(),
                                error: None,
                            });
                            true // Success
                        });

                        let _ = network_task.await;
                        let success = disk_task.await.unwrap_or(false);
                        
                        if success {
                            let _ = send.write_all(b"ACK").await;
                        }
                    }
                }
            });
        }
    });
    
    Ok(bound_port)
}

#[frb]
pub async fn send_file_quic(
    host_ip: String,
    port: u16,
    file_path: String,
    file_name: String,
    file_id: String,
    _session_key: Option<Vec<u8>>,
    sink: StreamSink<TransferProgressMsg>,
) -> Result<bool> {
    CANCEL_FLAG.store(false, Ordering::SeqCst);
    let client_config = configure_client()?;
    let bind_addr: SocketAddr = "0.0.0.0:0".parse()?;
    
    let mut endpoint = Endpoint::client(bind_addr)?;
    endpoint.set_default_client_config(client_config);
    
    let server_addr: SocketAddr = format!("{}:{}", host_ip, port).parse()?;
    
    let _ = sink.add(TransferProgressMsg {
        file_id: file_id.clone(),
        file_name: file_name.clone(),
        total_bytes: 0,
        bytes_transferred: 0,
        status: "connecting".to_string(),
        error: None,
    });
    
    let connecting = endpoint.connect(server_addr, "localhost")?;
    let connection = match tokio::time::timeout(std::time::Duration::from_secs(5), connecting).await {
        Ok(Ok(c)) => c,
        Ok(Err(e)) => {
            let _ = sink.add(TransferProgressMsg {
                file_id: file_id.clone(),
                file_name: file_name.clone(),
                total_bytes: 0,
                bytes_transferred: 0,
                status: "failed".to_string(),
                error: Some(e.to_string()),
            });
            return Ok(false);
        }
        Err(_) => {
            let _ = sink.add(TransferProgressMsg {
                file_id: file_id.clone(),
                file_name: file_name.clone(),
                total_bytes: 0,
                bytes_transferred: 0,
                status: "failed".to_string(),
                error: Some("Connection timed out".to_string()),
            });
            return Ok(false);
        }
    };
    
    let (mut send, mut recv) = match connection.open_bi().await {
        Ok(s) => s,
        Err(e) => {
            let _ = sink.add(TransferProgressMsg {
                file_id: file_id.clone(),
                file_name: file_name.clone(),
                total_bytes: 0,
                bytes_transferred: 0,
                status: "failed".to_string(),
                error: Some(e.to_string()),
            });
            return Ok(false);
        }
    };
    
    let (mut source, total_bytes): (Box<dyn tokio::io::AsyncRead + Unpin + Send>, u64) = if file_path.starts_with("tcp://") {
        let parts: Vec<&str> = file_path["tcp://".len()..].split('|').collect();
        let addr = parts[0];
        let size = parts.get(1).unwrap_or(&"0").parse::<u64>().unwrap_or(0);
        let stream = tokio::net::TcpStream::connect(addr).await?;
        (Box::new(stream), size)
    } else {
        let file = File::open(&file_path).await?;
        let size = file.metadata().await?.len();
        (Box::new(file), size)
    };
    
    let metadata_str = format!("{}|{}", file_name, total_bytes);
    let meta_bytes = metadata_str.as_bytes();
    send.write_all(&(meta_bytes.len() as u64).to_le_bytes()).await?;
    send.write_all(meta_bytes).await?;
    
    // 2. Decouple File Read and Network Send
    let chunk_size = calculate_chunk_size(total_bytes);
    
    // Dynamically scale the buffer based on file size to prevent network stalling
    let channel_capacity = calculate_channel_capacity(total_bytes, chunk_size);
    let (tx, mut rx) = mpsc::channel::<Vec<u8>>(channel_capacity);
    
    let sink_clone = sink.clone();
    let fid = file_id.clone();
    let fname = file_name.clone();

    // Disk Reader Task
    let disk_task = tokio::spawn(async move {
        let mut chunk = vec![0u8; chunk_size];
        loop {
            if CANCEL_FLAG.load(Ordering::SeqCst) { break; }
            match source.read(&mut chunk).await {
                Ok(0) => break, // EOF
                Ok(n) => {
                    let data = chunk[..n].to_vec();
                    if tx.send(data).await.is_err() {
                        break; // Network task dropped
                    }
                }
                Err(e) => {
                    let _ = sink_clone.add(TransferProgressMsg {
                        file_id: fid,
                        file_name: fname,
                        total_bytes,
                        bytes_transferred: 0,
                        status: "failed".to_string(),
                        error: Some(e.to_string()),
                    });
                    break;
                }
            }
        }
    });

    let mut bytes_transferred = 0;
    let mut network_success = true;

    // Network Sender Loop
    while let Some(data) = rx.recv().await {
        if CANCEL_FLAG.load(Ordering::SeqCst) {
            let _ = sink.add(TransferProgressMsg {
                file_id: file_id.clone(),
                file_name: file_name.clone(),
                total_bytes,
                bytes_transferred,
                status: "failed".to_string(),
                error: Some("Cancelled by user".to_string()),
            });
            network_success = false;
            break;
        }
        if let Err(e) = send.write_all(&data).await {
            let _ = sink.add(TransferProgressMsg {
                file_id: file_id.clone(),
                file_name: file_name.clone(),
                total_bytes,
                bytes_transferred,
                status: "failed".to_string(),
                error: Some(e.to_string()),
            });
            network_success = false;
            break;
        }
        bytes_transferred += data.len() as u64;
        
        let _ = sink.add(TransferProgressMsg {
            file_id: file_id.clone(),
            file_name: file_name.clone(),
            total_bytes,
            bytes_transferred,
            status: "transferring".to_string(),
            error: None,
        });
    }

    let _ = disk_task.await;

    if !network_success {
        return Ok(false);
    }

    send.finish().map_err(|e| anyhow::anyhow!("Stream finish error: {:?}", e))?;
    
    let mut ack = [0u8; 3];
    let _ = recv.read_exact(&mut ack).await;
    
    let _ = sink.add(TransferProgressMsg {
        file_id: file_id.clone(),
        file_name: file_name.clone(),
        total_bytes,
        bytes_transferred,
        status: "completed".to_string(),
        error: None,
    });
    
    endpoint.wait_idle().await;
    
    Ok(true)
}
