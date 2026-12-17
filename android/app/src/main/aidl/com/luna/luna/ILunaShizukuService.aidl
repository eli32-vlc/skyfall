package com.luna.luna;

interface ILunaShizukuService {
    int startDaemon(int port, String token);
    int getUid();
    void destroy();
}
