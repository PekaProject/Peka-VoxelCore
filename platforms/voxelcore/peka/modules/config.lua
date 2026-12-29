return {
    -- Drop an empty case and all installed parts when the block breaks.
    dropOnBreak = false,
    -- An inserted Creative USB grants the guest access to the world.
    creative = true,
    -- Volume of internal components across all cases, from 0 to 100
    mechanicsVolume = 80,
    -- Total RAM of running computers in MiB and the number of disk image files per world
    worldRamMiB = 96,
    volumeFiles = 65536,
    -- With internet disabled, only the in-world network is available. External access also
    -- requires a connected router and player approval for each address.
    internet = true,
    -- Percentage of the server tick shared by all open computers
    serverCpuPercent = 50,
    -- Per-player audio and video budget in KiB/s
    playerKiB = 512
}
