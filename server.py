from pyftpdlib.authorizers import DummyAuthorizer
from pyftpdlib.handlers import FTPHandler
from pyftpdlib.servers import FTPServer
import os

def run_ftp_server():
    # --- Configuration ---
    FTP_HOST = "0.0.0.0"  # Listen on all available network interfaces
    FTP_PORT = 21         # Standard FTP port
    FTP_USER = "user"
    FTP_PASS = "pass"
    # Create the directory if it doesn't exist
    FTP_DIRECTORY = "C:\\ftp_storage"
    os.makedirs(FTP_DIRECTORY, exist_ok=True)
    # --- End Configuration ---

    # Setup user authentication
    authorizer = DummyAuthorizer()
    # Add a user with full permissions (r, e, l, a, d, f, m, w)
    authorizer.add_user(FTP_USER, FTP_PASS, FTP_DIRECTORY, perm="elradfmw")

    # Setup the FTP handler
    handler = FTPHandler
    handler.authorizer = authorizer

    # Log to the console when clients connect/disconnect
    handler.banner = "pyftpdlib based ftpd ready."

    # Start the FTP server
    address = (FTP_HOST, FTP_PORT)
    server = FTPServer(address, handler)

    server.max_cons = 256
    server.max_cons_per_ip = 5

    print(f"Starting FTP server at {FTP_HOST}:{FTP_PORT} for user '{FTP_USER}'...")
    server.serve_forever()

if __name__ == "__main__":
    run_ftp_server()