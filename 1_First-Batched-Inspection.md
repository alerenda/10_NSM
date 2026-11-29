# A first batched inspection

This tutorial is inspired by the analysis reported in the ebook [NDR Essentials: A Practical Guide to Network Detection and Response](https://corelight.com/cp/ndr-essentials).

The goal of the tutorial is to perform batched inspection on stored traffic data and convert it into the various forms of network security monitoring data.
For this tutorial, traffic data consists of a small excerpt from a ransomware incident.


## 1. Setup

After successful configuration of the environment as per `0_Setup.md`, start the containers using

```bash
$ docker compose up -d
```

The PCAP file to be analyzed is provided in `pcaps/1_sample.pcap`.

## 2. *Full content* 

### Display basic statistics of the packet capture

- on tshark container, execute: 

```bash
$ capinfos /pcaps/1_sample.pcap
```
If you have Wireshark installed on your host, such info can be obtained with *Statistics* --> *Capture File Properties*

#### Questions Q1:
1. How many packets are represented in the file?
2. What is the file size?
<details>
<summary><em>Show answers</em></summary>

1. The file contains 26 packets
2. The total file size is 18 kB
   
</details>

### Visualization of full content data with Wireshark

![Wirehsark](images/1_wireshark.png)

### Visualization of full content data with tshark

Usage information can be obtained with `tshark --help` command, and is also available in the [docs](https://www.wireshark.org/docs/wsug_html_chunked/AppToolstshark.html)

Analyze the full content data with:

```bash
$ tshark -t ad -r /pcaps/1_sample.pcap
```

- `-r`: read packets from the specified file
- `-t`: configure output format of timestamps (ad = absolute date and time of capture)

Get an idea of the granularity of output of full content data analysis by executing the following commands:

- Show only one packet
```bash
$ tshark -c 1 -Vx -t ad -r /pcaps/1_sample.pcap
```

- Packet display filter (filter for HTTP traffic)
```bash
$ tshark -Y http -Vx -t ad -r  /pcaps/1_sample.pcap
```

## 3. *Extracted content*

### Extracting content with wireshark

On Wireshark click on *File* --> *Export Objects* --> *HTTP*

### Extracting content with tshark

- Extract HTTP objects from the PCAP file.
```bash
$ tshark -q -r /pcaps/1_sample.pcap --export-objects http,/tmp/1_sample.pcap-extractedfiles
```
- `-q` flag sets the quiet behavior: suppresses ordinary packet output \
- `--export-objects` specifies
  - the protocol to extract
  - the directory in which extracted files should be placed

Then, check the content of the directory
```bash
$ ls -alh /tmp/1_sample.pcap-extractedfiles/
```

Finally, check the actual content of the file
```bash
$ head -n 50 /tmp/1_sample.pcap-extractedfiles/smbexec.py
```

#### Questions Q2:
1. What file was extracted from the HTTP traffic? What does this reveal about the file transfer?
2. Perform a websearch for the extracted file. Which toolkit does it belong to, and what is its primary functionality?

<details>
<summary><em>Show answers</em></summary>

1. The file `smbexec.py` was transferred to the client over HTTP.

2. `smbexec.py` is part  of Fortra Impacket, a Python toolkit for interacting with network protocols. `smbexec.py` specifically provides remote command execution on Windows systems using SMB. It is commonly used by system administrators, penetration testers, red teams, and attackers as well.

</details>

## 4. *Transaction data*

Zeek, an open-source network traffic analysis engine, can be used to transform the network evidence, namely the PCAP file, into transaction data, structured records describing network connections and application-layer activity.

Open a shell in the running Zeek container:

```bash
$ docker compose exec zeek bash
```

Create a dedicated subfolder within the output folder `/out/1_sample`.

Then, analyze the PCAP file in batch mode:
```bash
$ zeek -C -r /pcaps/1_sample.pcap -e 'redef Log::default_logdir = "1_sample"; redef LogAscii::use_json=T;'
```

- The `-C` flag disables checksum checking; This is particularly useful when analyzing PCAP files because, due to checksum offloading, outgoing packets may have been captured before their checksums were computed by the NIC. Without this flag, Zeek may discard otherwise legitimate packets, resulting in incomplete network telemetry ([docs](https://docs.zeek.org/en/v8.2.1/tutorial/invoking-zeek.html)).
- The `-r` specifies to read traffic from a PCAP file instead of a live interface
- The two `redef` commands tell Zeek to log its files in a specific directory, and to provide JSON formatted output.

For this PCAP and configuration, Zeek generated four log files.

The `jq` command-line tool can be used to parse and visualize the json file.\
It works by applying a filter expression to JSON input.

The basic syntax is as follows:
```
jq '<filter>' <file>
```

Move in the log directory and execute the following commands:
```bash
$ jq . conn.log
```

Check the content of the HTTP log file.
```bash
$ jq . http.log
```

Finally, check the content of files.log.
```bash
$ jq . files.log
```

Interestingly, Zeek gives every connection a unique identifier (`uid`). \
Activity relating to the same connection gets the same UID across logs, thus the field can be used to link pieces of information from different files. \
Check it out: `jq -r '.uid' http.log; jq -r '.uid' conn.log; jq -r '.uid' files.log`

`jq` enables filtering:

```bash
$ jq '[."id.orig_h", ."id.resp_h"]' conn.log
```
For each connection, the command outputs a two-element JSON array containing the originator and responder IP addresses, respectively.


#### Questions Q3:
1. Discuss what you can observe from `conn.log`
2. Discuss what you can observe from `http.log`
3. Discuss what you can observe from `files.log`

<details>
<summary><em>Show answers</em></summary>

1. Instead of seeing 26 packets, a summary of what happened is obtained: how many connections (just 1), source and destination IP addresses and ports, protocol, metadata, elapsed time.
2. As the request was not encrypted, Zeek was able to obtain a wealth of information about HTTP session (method, uri, user-agent, status-code and status-msg, mime-types, ...) 
3. The log entry provides information regarding the file transferred in the session, correctly identifying it as a Python script.

</details>

#### Saving and reading TSV zeek logs 

By default, logs are stored in tsv format. After creating a dedicated `1_sample_tsv` folder, analyze the pcap file.
```bash
$ zeek -C -r /pcaps/1_sample.pcap -e 'redef Log::default_logdir = "1_sample_tsv";'
```

`zeek-cut` is a built-in command-line utility, particularly useful for human readable presentation of logs:

```bash
$ zeek-cut -m uid id.orig_h id.orig_p id.resp_h id.resp_p service < conn.log
```

- `zeek-cut` selects fields by name. When combining zeek-cut with filtering commands such as grep or awk, use zeek-cut first to avoid removing the required log headers.
-  `-m` preserves a minimal Zeek header. For subsequent Unix pipelines omit `-m`
-  `-d` converts epoch timestamps to readable dates (UTC in this shell). Without `-d`, timestamps remain numeric, which is useful for sorting and calculations.

## 5. *Alert data*
Alert data results from judgement of the activity observed by the sensor. \
Many tools can be used for producing alert data, including Zeek itself. \
Here, a popular and well established open source tool is used for byte-centric intrusion detection, named Suricata.

### Updating Suricata Rules

Suricata requires a rule set to generate alerts.
`suricata-update` is the official way to update and manage rules for Suricata. 

Start the container:

```bash
$ docker compose exec suricata bash
```

Then, download the Emerging Threats Open ruleset as follows. ET Open is a freely available, general-purpose IDS ruleset and is the default ruleset fetched by suricata-update:
```bash
$ suricata-update
```

An error may be raised (Reload command failed: b'Unable to connect socket to ...'). In the lab context, it is harmless: `suricata-update` tried send a reload command to an active suricata process, but there is no such process.

Check the rule file:
```bash
$ cat /var/lib/suricata/rules/suricata.rules
```

### Perform the analysis

Inside the container, create a dedicated subfolder within the output folder `/out/1_sample`.

Then, execute the batch analysis
```bash
$ suricata -r /pcaps/1_sample.pcap -l 1_sample
```

The resulting `fast.log` is empty: no alerts were generated by the loaded Emerging Threats rules for this PCAP.

![Detection](images/1_detectionissues.jpg)

### Create a custom rule and re-run the analysis


Suricata allows users to create custom rules.
A rule to detect the request of a file named "smbexec.py" would look like this:

```
alert http $HOME_NET any -> $EXTERNAL_NET any (           # Alert on HTTP traffic from internal to external hosts
    msg:"CUSTOM Potential Impacket smbexec.py Request";   # Message shown when the rule fires
    flow:established,to_server;                           # Match established connections, direction client -> server

    http.uri;                                             # Inspect the HTTP request URI
    content:"smbexec.py";                                 # Look for the string "smbexec.py"
    nocase;                                               # Case-insensitive match

    classtype:policy-violation;                           # Classify the alert as a policy violation
    sid:1000001;                                          # Unique signature ID for this custom rule
    rev:1;                                                # Revision number of the rule
)
```

Check the values of `HOME_NET` and `EXTERNAL_NET` defined in Suricata's default configuration file (`/etc/suricata/suricata.yaml`) by executing:

```bash
$ suricata --dump-config | grep -E 'vars.address-groups.(HOME_NET|EXTERNAL_NET)'
```

By default, `HOME_NET` includes the three private IPv4 address ranges defined in RFC 1918, while `EXTERNAL_NET` is defined as the complement of `HOME_NET`. \
In a real enterprise deployment, `HOME_NET` should be configured to reflect the actual networks being protected.


Inside the container, create a dedicated folder for custom rules  `/custom-suricata-rules/` (note that will be deleted after removing the container).

Then, create a file with the custom rule within the folder.
```bash
$ echo 'alert http $HOME_NET any -> $EXTERNAL_NET any (msg:"CUSTOM Potential Impacket smbexec.py Request"; flow:established,to_server; http.uri; content:"smbexec.py"; nocase; classtype:policy-violation; sid:1000001; rev:1;)' > ../custom-suricata-rules/custom.rules
```

Inside the container, create a dedicated subfolder within the output folder `/out/1_sample-custom`.

Finally, re-run the analysis, by specifying the path to the custom rule to be included.
```bash
$ suricata -r /pcaps/1_sample.pcap  -s ../custom-suricata-rules/custom.rules -l 1_sample-custom
```
- The `-s` option loads the custom rule in addition to the rules configured in `suricata.yaml`

Check the content of the json files created (`jq` may not be available in the suricata container, but the files can still be accessed from the host because the output directory is mounted as a bind mount)

```bash
$ jq . eve.json
$ jq 'select(.event_type=="alert")' eve.json
$ cat fast.log
```

#### Questions Q4:
1. Did the custom rule fire as expected?
2. Does it match a known artifact or detect a malicious behavior (e.g., file execution)?
3. What kind of information is provided in eve.json?
4. What potential false positives and false negatives could this signature produce? How could an attacker evade it?

<details>
<summary><em>Show answers</em></summary>

1. Yes!
2. It looks for the given name in the normalized http URI field.
3. The information provided in eve.json is similar to that of Zeek transaction data, but with a focus on the alert.
4. Open questions!

</details>

## Final remarks

- This toy example consists of only 26 packets, making batched inspection quite easy. In a real world scenario, network traces would not be so small. 
- Furthermore, an important limitation has been ignored so far: what happens when application-layer traffic is encrypted? With TLS, the payload may no longer be directly available for content inspection or file extraction.


# PCAP Analysis of encrypted traffic

Capture a new PCAP as follows:

- First, start tcpdump (set the correct interface)
```bash
$ sudo tcpdump -i <interface> -nn -s 0 -w 1_sample-encrypted.pcap 'tcp port 443'
```

- Then, on another terminal, make the request to github:
```bash
$ curl -L https://raw.githubusercontent.com/fortra/impacket/impacket_0_9_22/examples/smbexec.py -o smbexechttps.py
```

Note that the capture filter tcp port 443 records all TCP traffic on port 443 observed on network interface during the capture interval. Therefore, unrelated connections generated by other applications may also be present in the PCAP.\
If you have more than one connections, you can try to find the one related to the request by checking the github IP:

```bash
$ dig raw.githubusercontent.com A +short
```

Re-run the analysis and discuss what you observe.

#### Questions Q5:
1. Which NSM data types and protocol attributes remain observable when HTTP traffic is protected by TLS? 
2. Which information is no longer accessible without decryption?

## Extra: What about live inspection? An example with Zeek

For simplicity, HTTP traffic will be generated from inside the Zeek container itself and captured on the container's network interface (`eth0`).

Access the running Zeek container:

```bash
docker compose exec zeek bash
```

Install `curl` if it is not already available:

```bash
apt update
apt install -y curl
```

Create a dedicated directory for the output logs:

```bash
mkdir -p /out/3_live
cd /out/3_live
```


In the first terminal, start Zeek live inspection on the container's network interface:
```bash
zeek -C -i eth0
```
- `-i eth0`: captures traffic from the specified network interface, rather than reading a PCAP file;
- `-C`: disables packet checksum validation;

Zeek now monitors traffic continuously until the process is stopped.

Open a second terminal on the host and access the same container:

```bash
docker compose exec zeek bash
```

Generate two HTTP requests:

```bash
curl -v http://zeek.org/
curl -v -X WEIRD http://zeek.org/
```
- `-v`: verbose
- `-X`: specify the protocol to be used. In this case the WEIRD, non standard, HTTP method.

Return to the first terminal and stop Zeek using `Ctrl+C` and inspect the generated logs.

```bash
$ cat conn.log | zeek-cut -m uid id.orig_h id.orig_p id.resp_h id.resp_p service
$ cat weird.log | zeek-cut -m uid name
```

Discuss what can be observed.