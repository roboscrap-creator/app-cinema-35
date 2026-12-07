import socket
for h in ["kuziampmbltqdqkqyrlb.supabase.co","roboscrap-backend-l9t8.onrender.com","status.supabase.com","google.com"]:
    try:
        print("DNS OK", socket.gethostbyname(h), h)
    except Exception as e:
        print("DNS FALHA", type(e).__name__, h)
