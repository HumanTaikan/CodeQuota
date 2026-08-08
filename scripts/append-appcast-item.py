#!/usr/bin/env python3
"""Append a release item to the Sparkle appcast, creating the feed when absent."""

import os
import sys
import xml.etree.ElementTree as ElementTree

SPARKLE_NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
EMPTY_FEED = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="{namespace}">
    <channel>
        <title>CodeQuota</title>
        <description>Most recent CodeQuota releases</description>
        <language>en</language>
    </channel>
</rss>
""".format(namespace=SPARKLE_NAMESPACE)


def read_trusted_xml(path):
    """A DOCTYPE is the entry point for XXE and entity expansion; a generated feed never has one."""
    text = open(path, encoding="utf-8").read()
    if "<!DOCTYPE" in text or "<!ENTITY" in text:
        raise SystemExit(f"refusing to parse {path}: it declares a DTD or entities")
    return text


def load_channel(path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        tree = ElementTree.ElementTree(ElementTree.fromstring(read_trusted_xml(path)))
    else:
        tree = ElementTree.ElementTree(ElementTree.fromstring(EMPTY_FEED))
    channel = tree.getroot().find("channel")
    if channel is None:
        raise SystemExit(f"{path} has no <channel> element")
    return tree, channel


def drop_existing_version(channel, version):
    for item in channel.findall("item"):
        if item.findtext(f"{{{SPARKLE_NAMESPACE}}}shortVersionString") == version:
            channel.remove(item)


def first_item_index(channel):
    for index, child in enumerate(channel):
        if child.tag == "item":
            return index
    return len(channel)


def build_item(version, pub_date, url, signature, length):
    item = ElementTree.Element("item")
    ElementTree.SubElement(item, "title").text = f"Version {version}"
    ElementTree.SubElement(item, "pubDate").text = pub_date
    ElementTree.SubElement(item, f"{{{SPARKLE_NAMESPACE}}}version").text = version
    ElementTree.SubElement(item, f"{{{SPARKLE_NAMESPACE}}}shortVersionString").text = version
    ElementTree.SubElement(item, "enclosure", {
        "url": url,
        f"{{{SPARKLE_NAMESPACE}}}edSignature": signature,
        "length": length,
        "type": "application/octet-stream",
    })
    return item


def main():
    if len(sys.argv) != 7:
        raise SystemExit(
            "usage: append-appcast-item.py APPCAST VERSION PUB_DATE URL SIGNATURE LENGTH"
        )
    path, version, pub_date, url, signature, length = sys.argv[1:]
    if not signature:
        raise SystemExit("refusing to write an appcast item without an EdDSA signature")

    ElementTree.register_namespace("sparkle", SPARKLE_NAMESPACE)
    tree, channel = load_channel(path)
    drop_existing_version(channel, version)
    channel.insert(first_item_index(channel), build_item(version, pub_date, url, signature, length))
    ElementTree.indent(tree, space="    ")
    tree.write(path, encoding="utf-8", xml_declaration=True)
    print(f"appcast now lists {len(channel.findall('item'))} version(s), newest {version}")


if __name__ == "__main__":
    main()
